# The workers of `classicist-query--perl-parallel', on a stand-in for Diogenes.
#
# Run by tools/check-query-perl.py, which puts the Elisp's own Perl in the file
# named by CQ_PARALLEL.  Each author "found" is printed with a pause, the
# first ones the longest, so that the later are ready before their turn.
use strict;
use warnings;

package Diogenes::Search;
sub new { my $c = shift; bless { type => 'tlg', hits => 0, tlg_use_chronology => 1, @_ }, $c }
sub find {
    my ($q, $author) = @_;
    print "\0";
    select undef, undef, undef, 0.05 * (5 - $author % 5);
    die "bad pattern\n" if ($q->{bad} // 0) == $author;
    kill 'KILL', $$ if ($q->{killed} // 0) == $author;
    warn "warned $author\n" if ($q->{warned} // 0) == $author;
    $q->{hits} += 2;
    print "$author:a ";
    print "$author:b ";
}
sub pgrep {
    my $q = shift;
    $q->find($_ =~ tr/0-9//cdr) for @ARGV;
    $q->find("$_") for grep { $q->{req_auth_wk}{$_} } @{ $q->{tlg_ordered_authnums} };
    return 'done';
}
package Diogenes::Indexed;
our @ISA = ('Diogenes::Search');
sub do_word_search {
    my $q = shift;
    print STDERR '>>', [], "\n";
    $q->find($_) for grep { exists $q->{word_counts}{$_} } @{ $q->{tlg_ordered_authnums} };
    return 'done';
}
package main;
do $ENV{CQ_PARALLEL} or die $@ || $!;
cq_parallel(4);

my @dated = qw(0005 0001 0007 0003 0002 0009 0004);
my %all = map { $_ => {} } @dated[0 .. 5];
sub try_it {
    my ($title, $code) = @_;
    pipe my $r, my $w or die;
    my $pid = fork;
    unless ($pid) {
        close $r;
        open STDOUT, '>&', $w;
        close STDERR;
        open STDERR, '>', \my $errors;
        my $q = eval { $code->() };
        my $end = $@ ? "died" : "hits $q->{hits}";
        $| = 1;
        print $end, length($errors // '') ? " | $errors" : '';
        require POSIX; POSIX::_exit(0);
    }
    close $w;
    my $said = do { local $/; <$r> };
    waitpid $pid, 0;
    $said =~ s/\s+/ /g;
    print "$title $said\n";
}
my $by_index = sub {
    my @more = @_;
    sub {
        my $q = Diogenes::Indexed->new(word_counts => \%all, tlg_ordered_authnums => \@dated, @more);
        $q->do_word_search; $q;
    };
};
try_it('index, in the order of date', $by_index->());
try_it('index, a warning in its place', $by_index->(warned => 7));
try_it('index, a worker killed', $by_index->(killed => 7));
try_it('index, an error', $by_index->(bad => 7));
try_it('pattern, whole authors then chosen works', sub {
    my $q = Diogenes::Search->new(filtered => 1, tlg_ordered_authnums => \@dated,
                                  req_auth_wk => { '0003' => { '001' => 1 }, '0001' => { '002' => 1 } });
    @ARGV = ('tlg0009.txt', 'tlg0002.txt');
    $q->pgrep; $q;
});

# THE PROGRAM KILLED ALONE, its workers left to notice: none may remain.
pipe my $r, my $w or die;
my $pid = fork;
unless ($pid) {
    close $r;
    open STDOUT, '>&', $w;
    my %many = map { sprintf('%04d', $_) => {} } 1 .. 200;
    my $q = Diogenes::Indexed->new(word_counts => \%many, tlg_ordered_authnums => [ sort keys %many ]);
    $q->do_word_search;
    exit;
}
close $w;
sysread $r, my $some, 1;
kill 'KILL', $pid;
waitpid $pid, 0;
# THE PIPE ENDS when the last process holding it has gone.
my $ended = eval { local $SIG{ALRM} = sub { die }; alarm 5; 1 while sysread $r, $some, 4096; alarm 0; 1 };
print 'the program killed, its workers ', ($ended ? 'gone' : 'STILL RUNNING'), "\n";
