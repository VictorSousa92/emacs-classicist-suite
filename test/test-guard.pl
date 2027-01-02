# The look at the first letter that `cq_guard' puts before Diogenes' patterns.
#
# Run by tools/check-query-perl.py, which puts the Elisp's own Perl in the file
# named by CQ_GUARD.  The stand-in makes a word's pattern as Diogenes::Indexed
# does, shorter between the letters; the passage is marked as its search does.
use strict;
use warnings;

package Diogenes::Indexed;
our $lookback = '(?<![A-Z/=)(|]\*)(?<![A-Z/=)(|])';
our $otherwise = 0;
sub make_tlg_regexp {
    my ($self, $word) = @_;
    my $w = quotemeta $word;
    $w =~ s#(?<=[A-Z])(?=[A-Z])#[\\x80-\\xff-]*#g;
    $w =~ s#^([AEHIOWU])(\\[()])#(?:$1$2|\\*$2$1)#;
    $w .= '(?![A-Z/=|])';
    return ($lookback . $w, '\\*?' . $w);
}
sub make_big_regexp {
    my $self = shift;
    for my $set (@{ $self->{word_set} }) {
        my @r;
        for my $word (sort { length $b <=> length $a } @$set) {
            next unless $self->{found_word}{$word};
            my ($whole, $r) = $self->make_tlg_regexp($word);
            $self->{tlg_regexps}{$word} = $whole;
            push @r, "(?:$r)";
        }
        push @{ $self->{pattern_list} }, ($otherwise ? '(?:)' : '') . $lookback . join '|', @r
            if @r;
    }
}

package main;
my $plain = \&Diogenes::Indexed::make_big_regexp;
do $ENV{CQ_GUARD} or die $@ || $!;
cq_guard();
my $guarded = \&Diogenes::Indexed::make_big_regexp;

# CAPITALS, a breathing before its letter, a word within another, one cut at
# the end of a line, and two that begin as a form does.
my $passage = "LE/GW KAI\\ *LE/GW E)LE/GOMEN *)ELE/GOMEN LE/GWN KATALE/GW"
    . " LE-\x80GOMEN LE/GW, E)LE/GOMENOS (LE/GW) *KAI/ KAI/";

sub made {
    my ($how, @sets) = @_;
    my %words = map { $_ => 1 } map { @$_ } @sets;
    my $q = bless { word_set => \@sets, found_word => \%words,
                    pattern_list => [], tlg_regexps => {} }, 'Diogenes::Indexed';
    $how->($q);
    return $q;
}
sub marked {
    my $q = shift;
    my $n = 0;
    my $text = $passage;
    for (@{ $q->{pattern_list} }) {
        $text =~ s#(~hit~[^~]*~)|((?:\*[)(/\\\\=+|']*)?$_[)(/\\\\=+|']*)#
            if ($2) { $n++; "~hit~$2~" } else { $1 } #ge;
    }
    my @at;
    for my $word (sort keys %{ $q->{tlg_regexps} }) {
        my $r = $q->{tlg_regexps}{$word};
        push @at, "$word $-[0]" while $passage =~ m#$r#g;
    }
    return ($text . join(',', @at), $n);
}
sub try_it {
    my ($title, @sets) = @_;
    my ($old, $new) = (made($plain, @sets), made($guarded, @sets));
    my ($p, $r) = map { [ @{ $_->{pattern_list} } ] } $old, $new;
    my $changed = grep { $p->[$_] ne $r->[$_] } 0 .. $#$p;
    my @words = keys %{ $old->{tlg_regexps} };
    my $asked = grep { $old->{tlg_regexps}{$_} ne $new->{tlg_regexps}{$_} } @words;
    print "$title changed $changed of ", scalar @$p, ", words $asked of ", scalar @words, "\n";
    my ($a, $n) = marked($old);
    my ($b) = marked($new);
    print "$title, what is found ", ($a eq $b ? 'same' : 'DIFFERENT'), ", $n found\n";
}
my @forms = ('LE/GW', 'E)LE/GOMEN', 'LEGOMEN', 'LE/GWN');
try_it('one set, its patterns guarded', [ @forms, 'KAI/' ]);
try_it('one set', [ @forms, 'KAI/' ]);
try_it('two sets', [ @forms ], [ 'KAI/' ]);
try_it('a form of one word', [ 'LE/GW' ]);
try_it('a form that begins otherwise', [ 'LE/GW', "'LE/GW" ]);
$Diogenes::Indexed::otherwise = 1;
try_it('a pattern made otherwise', [ 'LE/GW', 'KAI/' ]);
