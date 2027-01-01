# The one-pass lookup of `cq_index_sets', on a small word list written as the
# TLG writes its own: blocks of 8192 bytes, each word after its count, whose
# bytes have the high bit set.
#
# Run by tools/check-query-perl.py.  The stand-in for Diogenes' own lookup says
# when it is asked, and whether texts were chosen at the time.
use strict;
use warnings;
use File::Temp 'tempdir';
do $ENV{CQ_HELPERS} or die $@ || $!;

my $dir = tempdir(CLEANUP => 1) . '/';
my @blocks = ([ ["\x81", 'KAI/'], ["\x82\x83", 'LE/GW'], ["\x85", 'LE/GWN'] ],
              [ ["\x81", "'LE/GON"], ["\x84", 'LE/GON'], ["\x81", 'LEGO/N'] ]);
open my $f, '>:raw', $dir . 'tlgwlist.inx' or die $!;
for my $b (@blocks) {
    my $text = join '', map { $_->[0] . $_->[1] } @$b;
    print $f $text, "\0" x (8192 - length $text);
}
close $f;

package Stub;
our @asked;
sub parse_wlinx { (0, 1) }
sub read_index {
    my ($q, $bare) = @_;
    push @asked, $bare . ($q->{filtered} ? ' FILTERED' : '');
    for my $b (0 .. 1) {
        my $place = 0;
        for my $w (map { $_->[1] } @{ $blocks[$b] }) {
            $place++;
            # LEFT OUT OF THE PASS'S REACH only by the test that says so.
            (my $letters = $w) =~ s/[^A-Z]//g;
            $q->{word_list}{$w} ||= [1, $b, $place] if $letters =~ /\Q$bare\E/;
        }
    }
    return ({}, ());
}
package main;

sub try_it {
    my ($title, @elements) = @_;
    my $q = bless { cdrom_dir => $dir, filtered => 1, word_list => {} }, 'Stub';
    @Stub::asked = ();
    my @sets = cq_index_sets($q, @elements);
    print "$title ", join(' + ', map { join ' ', map { my $w = $_; "$w=" . join ',', @{ $q->{word_list}{$w} } } @$_ } @sets),
        ' | asked ', join(', ', @Stub::asked), ' | chosen ', $q->{filtered}, "\n";
}
try_it('exact forms, in their own order',
       { index => ['kai/'] }, { index => ['le/gwn', 'le/gw', 'le/gon', 'le/gon'] });
try_it('a form not in the list', { index => ['le/gwn', 'mh/'] });
try_it('without diacritics', { index => ['legon'], loose => 1 });

# THE PATTERNS HANDED OVER COMPILED, by both routes, and an empty rejection
# left empty, since a pattern of nothing would reject every passage.
{
    package Diogenes::Indexed;
    sub make_big_regexp { $_[0]{pattern_list} = ['own'] }
}
my $q = {};
cq_apply($q, ['a', 'b'], '');
my $i = bless {}, 'Diogenes::Indexed';
cq_index_lend(['a'], 'r');
$i->make_big_regexp;
print 'patterns compiled ',
    join(' ', map { ref || 'text' } @{ $q->{pattern_list} }, $i->{pattern_list}[0], $i->{reject_pattern}),
    " | none rejected: '$q->{reject_pattern}'\n";
