# The one-pass reading of the counts of `cq_counts', on small files written as
# the TLG writes its own: where each block begins; for each word a byte, the
# length of its entry and the entry; and three bytes for each work.
#
# Run by tools/check-query-perl.py.  The stand-in for Diogenes' own reading
# says which words were left to it.
use strict;
use warnings;
use File::Temp 'tempdir';

package Diogenes::Indexed;
our @asked;
sub parse_wcnts {
    my $self = shift;
    @asked = grep { not $self->{found_word}{$_} } map { ref $_ ? @$_ : $_ } @_;
}
sub read_index { my $self = shift; "asked $_[0], chosen $self->{filtered}" }

package main;
do $ENV{CQ_GUARD} or die $@ || $!;
cq_counts();
my $dir = tempdir(CLEANUP => 1) . '/';
sub put { open my $f, '>:raw', $dir . $_[0] or die $!; print $f $_[1]; close $f }

# THE WORKS: 200 of them, two an author.
put('TLGAWLST.INX', join '', map {
    my ($a, $w) = (1 + int($_ / 2), 1 + $_ % 2);
    pack 'C3', $a >> 6, (($a & 63) << 2) + ($w >> 8), $w & 255 } 0 .. 199);
# AN ENTRY from places in that list and counts, in each of the forms there are.
sub entry {
    my ($at, $out) = (-1, '');
    while (my ($work, $count) = splice @_, 0, 2) {
        my $step = $work - $at;
        $at = $work;
        my $small = $count < 4 ? $count : 0;
        $out .= $step < 32 ? pack('C', ($step << 2) + $small)
            : pack('C2', 0x80 + (($step >> 8) << 2) + $small, $step & 255);
        next if $small;
        $out .= $count < 128 ? pack('C', $count)
            : $count < 32768 ? pack('C2', 0x80 + ($count >> 8), $count & 255)
            : pack('C3', 0, $count >> 8, $count & 255);
    }
    my $n = length $out;
    return "\1" . ($n < 128 ? pack('C', $n) : pack('C2', 0x80 + ($n >> 8), $n & 255)) . $out;
}
my @blocks = (entry(0, 2, 1, 1) . entry(map { $_ => 1 } 0 .. 149) . entry(3, 5, 190, 700),
              entry(0, 40000) . entry(4, 1));
put('TLGWCINX.INX', pack 'N2', 0, length $blocks[0]);
put('TLGWCNTS.INX', join '', @blocks);

sub try_it {
    my ($title, $words, %more) = @_;
    my $q = bless { cdrom_dir => $dir, %more,
                    word_list => { A => [3, 0, 1], B => [150, 0, 2], C => [705, 0, 3],
                                   D => [40000, 1, 1], E => [9, 1, 2] } }, 'Diogenes::Indexed';
    @Diogenes::Indexed::asked = ();
    $q->parse_wcnts(@$words);
    my $c = $q->{word_counts} || {};
    my @c;
    for my $a (sort keys %$c) {
        for my $w (sort keys %{ $c->{$a} }) {
            push @c, map { "$a.$w:$_=$c->{$a}{$w}{$_}" } grep { $_ ne 'B' } sort keys %{ $c->{$a}{$w} };
        }
    }
    print "$title @c | totals ",
        join(' ', map { "$_=$q->{word_total}{$_}" } sort keys %{ $q->{word_total} || {} }),
        ' | found ', join('', sort keys %{ $q->{found_word} || {} }),
        ' | left ', join('', @Diogenes::Indexed::asked), "\n";
}
try_it('every form of a count', [qw(C A B D)]);
try_it('a total that does not agree', [ ['A'], [ 'E', 'X' ] ]);
try_it('texts chosen', [qw(A C D)], filtered => 1, req_authors => { '0002' => 1 },
       req_auth_wk => { '0096' => { '001' => 1 } });
try_it('authors left out by a file', ['A'], blacklist_file => 'x');
my $q = bless { filtered => 1 }, 'Diogenes::Indexed';
print 'a lookup ', $q->read_index('LEGW'), ", after it $q->{filtered}\n";
