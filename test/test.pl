use strict; use warnings;
use FindBin; require($ENV{CQ_HELPERS} || "$FindBin::Bin/cq.pl");
package Diogenes::UnicodeInput;
# Stand-in: a form spelt as the raw text spells it (Greek upper-case beta;
# Latin as given, any case).
sub unicode_pattern { my ($self, $p) = @_; return $p =~ /[a-z]/ && $p !~ /[)(\/=\\|+]/ && $p =~ /^[a-z]+$/ && $main::lang eq 'latin' ? "(?i:\Q$p\E)" : quotemeta uc $p }
package main;
our $lang;
my $q = bless {}, 'Diogenes::Search';

my %greek = (
 '3b3' => "FHSI\\ GA/R ME POIHTH\\N EI)=NAI QEW=N, KAI\\ W(S KAINOU\\S POIOU=NTA QEOU\\S TOU\\S D' A)RXAI/OUS OU) NOMI/ZONTA E)GRA/YATO TOU/TWN AU)TW=N E(/NEKA, W(/S FHSIN.",
 '4e6' => "SU\\ DE\\ DH\\ PRO\\S DIO/S, W)= EU)QU/FRWN, OU(TWSI\\ A)KRIBW=S OI)/EI E)PI/STASQAI PERI\\ TW=N QEI/WN O(/PH| E)/XEI, KAI\\ TW=N O(SI/WN TE KAI\\ A)NOSI/WN, W(/STE TOU/TWN OU(/TW PRAXQE/NTWN W(S SU\\ LE/GEIS, OU) FOBH=| DIKAZO/MENOS TW=| PATRI\\ O(/PWS MH\\ AU)= SU\\ A)NO/SION PRA=GMA TUGXA/NH|S PRA/TTWN;",
 '6b5' => "*KAI\\ E)/TI GE TOU/TWN QAUMASIW/TERA, W)= *SW/KRATES, A(\\ OI( POLLOI\\ OU)K I)/SASIN.",
 '7b8' => "A)=R' A)\\N EI) DIAFEROI/MEQA E)GW/ TE KAI\\ SU\\ PERI\\ A)RIQMOU= O(PO/TERA PLEI/W, H( PERI\\ TOU/TWN DIAFORA\\ E)XQROU\\S A)\\N H(MA=S POIOI= KAI\\ O)RGI/ZESQAI A)LLH/LOIS, H)\\ E)PI\\ LOGISMO\\N E)LQO/NTES PERI/ GE TW=N TOIOU/TWN TAXU\\ A)\\N A)PALLA-\x81\x82GEI/MEN;",
 '7d7' => "*)ALL' E)/STIN AU(/TH H( DIAFORA/, W)= *SW/KRATES, KAI\\ PERI\\ TOU/TWN.",
 'x1'  => "TI/ E)STI TOU/TWN A)LHQE/S.",
 'x2'  => "KAI\\ E)/STIN. TOU/TWN DE\\ OU)DEI/S.",
 'x3'  => "E)STI\\ KAI\\ TOU/TWN TI.",
 'x4'  => "TOU/TWN DE\\ E)/STI-\x81\x86N A)/LLO.",
);
my %latin = (
 'l1' => "Arma uirumque cano, Troiae qui primus ab oris Italiam fato profugus.",
 'l2' => "Laviniaque uenit litora, multum ille et ter-\x81\x85ris iactatus et alto.",
);

# Diogenes' loop, as in Search.pm: pattern 0 over the buffer, the sentence
# cut around each match, every pattern tried on it by the plain path
# (highlight off), the rejection last.
sub search {
    my ($passages, $patterns, $reject) = @_;
    my @order = sort keys %$passages;
    my $buf = join '', map { "\x81\x83 " . $passages->{$_} . " " } @order;
    my (%seen, @found);
    my $p0 = $patterns->[0];
    while ($buf =~ m#$p0#g) {
        my ($ms, $me) = ($-[0], pos $buf);
        my $start = $ms; $start-- while $start > 0 and substr($buf, $start - 1, 1) !~ /[.;]/;
        my $end = $me;   $end++ while $end < length $buf and substr($buf, $end, 1) !~ /[.;]/;
        next if $seen{$start}++;
        my $result = substr $buf, $start, $end - $start + 1;
        my %m; my $n = 0;
        for my $pat (@$patterns) { $m{$n}++ if $result =~ /$pat/; $n++ }
        next unless keys %m >= @$patterns;
        next if $reject and $result =~ m/$reject/;
        (my $head = $result) =~ s/^[\x80-\xff ]+//;
        my ($label) = grep { index($passages->{$_}, substr($head, 0, 12)) >= 0 } @order;
        push @found, $label // '?';
    }
    return @found;
}
sub run {
    my ($title, $l, $passages, @elements) = @_;
    $lang = $l;
    my ($patterns, $reject) = cq_patterns($q, $l, @elements);
    my @r = search($passages, $patterns, $reject);
    printf "%-62s %s\n", $title, @r ? join(' ', @r) : '(none)';
}
my @eimi = qw!ei)mi/ ei)= e)sti/ e)sti/n e)/sti e)/stin e)sti e)sti\ w)= ei)=nai ei/men e/ntwn!;
my $E  = { forms => \@eimi, whole => 1, first => 1 };
my $T  = sub { +{ forms => ['tou/twn'], %{ $_[0] || {} } } };
run('εἰμί + τούτων, both anywhere in the sentence', 'greek', \%greek, $E, $T->());
run('εἰμί, then τούτων after it, anywhere', 'greek', \%greek, $E, $T->({ relation => 'after' }));
run('εἰμί, then τούτων after it within 3 words', 'greek', \%greek, $E, $T->({ relation => 'after', within => 3 }));
run('εἰμί, then τούτων after it within 1 word', 'greek', \%greek, $E, $T->({ relation => 'after', within => 1 }));
run('εἰμί, then τούτων within 2 words, either side', 'greek', \%greek, $E, $T->({ within => 2 }));
run('τούτων first, εἰμί before it within 1 word', 'greek', \%greek, { %{ $T->() }, first => 1 }, { forms => \@eimi, whole => 1, relation => 'before', within => 1 });
run('τούτων first, εἰμί after it within 2 words (broken word)', 'greek', \%greek, { %{ $T->() }, first => 1 }, { forms => \@eimi, whole => 1, relation => 'after', within => 2 });
run('εἰμί + τούτων, not καί within 2 words after the first', 'greek', \%greek, $E, $T->(),
    { forms => ['kai\\'], negate => 1, lead => 1, trail => 1, relation => 'after', within => 2 });
run('Latin: terris (broken over the line) then alto within 3', 'latin', \%latin, { forms => ['terris'], whole => 1, first => 1 }, { forms => ['alto'], whole => 1, relation => 'after', within => 3 });
run('Latin: arma then cano within 1 (no: uirumque between)', 'latin', \%latin, { forms => ['arma'], whole => 1, first => 1 }, { forms => ['cano'], whole => 1, relation => 'after', within => 1 });
run('Latin: arma then cano within 2', 'latin', \%latin, { forms => ['arma'], whole => 1, first => 1 }, { forms => ['cano'], whole => 1, relation => 'after', within => 2 });
