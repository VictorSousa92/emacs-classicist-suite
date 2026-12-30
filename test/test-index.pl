use strict; use warnings;
use FindBin; require($ENV{CQ_HELPERS} || "$FindBin::Bin/cq.pl");
package Diogenes::UnicodeInput;
# AS THE REAL ONE DOES: for an object of Diogenes::Indexed, the word-list key
# (bare capitals); for a Diogenes::Search, a pattern for the text.
sub unicode_pattern { my ($self, $p) = @_;
  if (ref $self eq 'Diogenes::Indexed') { (my $k = uc $p) =~ s/[^A-Z]//; return $k }
  return quotemeta uc $p }
package Diogenes::Search;
package Diogenes::Indexed;
our @ISA = ('Diogenes::Search');
# Stand-in: the word list is the words of the passages; read_index fills
# word_list for the entries beginning with the bare letters, as the real one
# does; make_big_regexp pushes one pattern a set that has a word found.
our %WORDLIST;
sub new { my ($c, %o) = @_; bless {%o, pattern_list => []}, $c }
sub read_index { my ($self, $bare) = @_;
  my @w = grep { (my $b = $_) =~ s/[^A-Z]//g; index($b, $bare) == 0 } keys %WORDLIST;
  $self->{word_list}{$_} = [1, 0, 0] for @w; return ({ map { $_ => 1 } @w }, @w) }
sub make_big_regexp { my $self = shift;
  for my $set (@{ $self->{word_set} }) {
    my @found = grep { $WORDLIST{$_} } @$set;
    push @{ $self->{pattern_list} }, '(?:' . join('|', map { quotemeta } @found) . ')' if @found } }
sub do_search { my ($self, @sets) = @_; $self->{word_set} = [@sets]; $self->{pattern_list} = [];
  $self->{reject_pattern} = 'CONVERTED-BY-DO-SEARCH'; $self->make_big_regexp; }
package main;

my %greek = (
 '3b3' => "FHSI\\ GA/R ME POIHTH\\N EI)=NAI QEW=N, KAI\\ W(S KAINOU\\S POIOU=NTA QEOU\\S TOU\\S D' A)RXAI/OUS OU) NOMI/ZONTA E)GRA/YATO TOU/TWN AU)TW=N E(/NEKA, W(/S FHSIN.",
 '4e6' => "SU\\ DE\\ DH\\ PRO\\S DIO/S, W)= EU)QU/FRWN, OU(TWSI\\ A)KRIBW=S OI)/EI E)PI/STASQAI PERI\\ TW=N QEI/WN O(/PH| E)/XEI, KAI\\ TW=N O(SI/WN TE KAI\\ A)NOSI/WN, W(/STE TOU/TWN OU(/TW PRAXQE/NTWN W(S SU\\ LE/GEIS;",
 '6b5' => "*KAI\\ E)/TI GE TOU/TWN QAUMASIW/TERA, W)= *SW/KRATES, A(\\ OI( POLLOI\\ OU)K I)/SASIN.",
 '7b8' => "A)=R' A)\\N EI) DIAFEROI/MEQA E)GW/ TE KAI\\ SU\\ PERI\\ TOU/TWN DIAFORA\\ E)XQROU\\S A)\\N H(MA=S POIOI= TAXU\\ A)\\N A)PALLA-\x81\x82GEI/MEN;",
 '7d7' => "*)ALL' E)/STIN AU(/TH H( DIAFORA/, W)= *SW/KRATES, KAI\\ PERI\\ TOU/TWN.",
 'x1'  => "TI/ E)STI TOU/TWN A)LHQE/S.",
 'x2'  => "KAI\\ E)/STIN. TOU/TWN DE\\ OU)DEI/S.",
 'x3'  => "E)STI\\ KAI\\ TOU/TWN TI.",
);
%Diogenes::Indexed::WORDLIST = map { $_ => 1 } map { grep { /[A-Z]/ } split /[\s,.;]+/ } values %greek;

sub search {
    my ($patterns, $reject) = @_;
    my @order = sort keys %greek;
    my $buf = join '', map { "\x81\x83 $greek{$_} " } @order;
    my $scan = '(?:' . join('|', @$patterns) . ')';
    my (%seen, @found);
    while ($buf =~ m#$scan#g) {
        my ($ms, $me) = ($-[0], pos $buf);
        my $start = $ms; $start-- while $start > 0 and substr($buf, $start - 1, 1) !~ /[.;]/;
        my $end = $me;   $end++ while $end < length $buf and substr($buf, $end, 1) !~ /[.;]/;
        next if $seen{$start}++;
        my $result = substr $buf, $start, $end - $start + 1;
        my $n = grep { $result =~ /$_/ } @$patterns;
        next unless $n >= @$patterns;
        next if $reject and $result =~ m/$reject/;
        (my $head = $result) =~ s/^[\x80-\xff ]+//;
        my ($label) = grep { index($greek{$_}, substr($head, 0, 12)) >= 0 } @order;
        push @found, $label // '?';
    }
    return @found;
}
my @eimi = qw!ei)mi/ ei)= e)sti/ e)sti/n e)/sti e)/stin e)sti e)sti\ w)= ei)=nai ei/men e/ntwn!;
sub run {
    my ($title, @elements) = @_;
    my $q = Diogenes::Indexed->new(type => 'tlg');
    my @sets = cq_index_sets($q, @elements);
    my ($patterns, $reject) = cq_index_patterns($q, 'greek', @elements);
    cq_index_lend($patterns, $reject);
    $q->do_search(@sets);
    my @r = search($q->{pattern_list}, $q->{reject_pattern});
    printf "%-56s %s   [%d sets, %d patterns, reject %s]\n", $title, (@r ? join(' ', @r) : '(none)'),
        scalar @sets, scalar @{ $q->{pattern_list} }, ($q->{reject_pattern} eq 'CONVERTED-BY-DO-SEARCH' ? 'NOT LENT' : 'ours');
}
my $E = { forms => \@eimi, index => \@eimi, whole => 1, first => 1 };
my $T = sub { +{ forms => ['tou/twn'], index => ['tou/twn'], whole => 1, lead => 1, trail => 1, %{ $_[0] || {} } } };
run('εἰμί + τούτων, anywhere in the sentence', $E, $T->());
run('εἰμί, then τούτων after it, anywhere', $E, $T->({ relation => 'after' }));
run('εἰμί, then τούτων after it within 3 words', $E, $T->({ relation => 'after', within => 3 }));
run('εἰμί, then τούτων after it within 1 word', $E, $T->({ relation => 'after', within => 1 }));
run('εἰμί, then τούτων within 2 words, either side', $E, $T->({ within => 2 }));
run('εἰμί + τούτων, not καί within 2 after the first', $E, $T->(),
    { forms => ['kai\\'], negate => 1, lead => 1, trail => 1, relation => 'after', within => 2 });
