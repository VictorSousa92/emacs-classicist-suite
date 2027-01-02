#!/usr/bin/env python3
"""openiti-list.py -- choose the works of OpenITI that go among the Arabic texts.

    python3 tools/openiti-list.py METADATA.csv > openiti-list.tsv

METADATA is `OpenITI_Github_clone_metadata_light.csv', from
https://github.com/OpenITI/kitab-metadata-automation (output/).  What this writes
is read by `graeco-arabic-index.py', a work on a line: its subject, the state of
the files it is taken from, its file, its author, title and edition.

THE SUBJECTS ARE CHOSEN HERE, and OpenITI's tags followed for theology, the
sciences and medicine alone: they are made by several hands for several ends, and
have the ethics of Miskawayh under law.  One version of each work, that OpenITI
itself calls its first; none that is uncorrected OCR, and none later than 1300 AH.
"""

import csv
import os
import re
import subprocess
import sys
import unicodedata
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

# THE WORKS BY THEIR AUTHORS: every one (*), or those that are named, or every one
# but those after a minus.
CHOSEN = {
    "Philosophy": """
0243HarithMuhasibi: MaiyyatCaql
0300Anonymous: Siyasa
0313IbnZakariyyaRazi: FimaBacdTabica SiraFalsafiyya TibbRuhani
0375IkhwanSafa: *
0381MuhammadIbnYusufCamiri: *
0387KatibKhwarizmi: MafatihCulum
0411HamidDinKirmani: *
0414AbuHayyanTawhidi: Imtac Muqabasat Sadaqa
0421Miskawayh: HawamilWaShawamil TahdhibAkhlaq
0456IbnHazm: TaqribLiHaddMantiq FaslFiMacrifatNafs AkhlaqWaSiyar
0458IbnMarzuban: *
0505Ghazali: MaqasidFalasifa Tahafut MicyarCilm MahkNazar MizanCamal MacarijQuds Munqidh
0520IbnWalidTurtushi: SirajMuluk
0521IbnMuhammadBatalyawsi: Hadaiq
0533IbnBajja: *
0547AbuBarakatBaghdadi: *
0548Shahrastani: MusaracatFalasifa
0581IbnTufayl: *
0587Suhrawardi: *
0590IbnNasrJalalDinShayzari: ManhajMasluk
0606FakhrDinRazi: MatalibCaliya LawamicBayyinat MabahithMashriqiyya NafsWaRuh
0625AbuMuhammadIbnRushd: *
0646IbnNamawarKhunaji: *
0658HasanMucaddil: MacrifatNafs
0672NasirDinTusi: MasaricMusaric TafsirIsharat TajridMantiq
0683IbnMansurIbnKammuna: JadidFiHikma
0685IbnCibri: MukhtasarFiCilmNafsInsaniyya
0728IbnTaymiyya: RaddCalaMantiqiyyin DarTacarud Safadiyya MasalaFiTawhidFalasifa
0774IbnMuhammadShamsDinIbnMawsili: HusnSuluk
0803IbnCarafaWarghami: MukhtasarFiMantiq
0816IbnMuhammadSharifJurjani: Tacrifat
0911Suyuti: SawnMantiq
1050SadrDinShirazi: HikmaMutacaliya MabdaWaMacad Mashacir
1158IbnCaliFaruqiTahanawi: KashshafIstalahat
1205MurtadaZabidi: HikmatIshraq
""",
    "Medicine": """
0243YuhannaIbnMasawayh: *
0313IbnZakariyyaRazi: HawiFiTibb MansuriFiTibb
0400AbuQasimZahrawi: *
0428IbnSina: QanunFiTibb UrjuzaFiTibb
0430AbuNucaymIsbahani: TibbNabawi
0460IbnButlan: *
0592IbnCaliFakhrDinIbnDahhan: -TaqwimNazar
0595IbnRushdHafid: KulliyyatFiTibb
0748Dhahabi: TibbNabawi
0751IbnQayyimJawziyya: TibbNabawi
""",
    "Sciences": """
0255Jahiz: Hayawan
0273AbuMacsharBalkhi: *
0380Qabisi: *
0430IbnHaytham: *
0440AbuRayhanBiruni: *
0626YaqutHamawi: MucjamBuldan
0672NasirDinTusi: TahrirMajisti
0682ZakariyyaQazwini: *
0808MuhammadDamiri: HayatHayawanKubra
0852SirajDinIbnWardi: CajaibNabatat KharidatCajaib
0873IbnShahinZahiri: Isharat
""",
    "Theology": """
0570IbnYahyaSamawalMaghribi: *
0324Ashcari: *
0403AbuBakrBaqillani: -IcjazQuran -IntisarLiQuran -IntisarQuran -Intisar -TaqribWaIrshad
0415QadiCabdJabbar: -MutashabihQuran -TanzihQuran
0429IbnTahirBaghdadi: FarqBaynaFiraq UsulDin
0456IbnHazm: FisalFiMilal
0478ImamHaramaynJuwayni: Irshad LumacAdilla ShamilFiUsulDin CaqidaNizamiyya
0606FakhrDinRazi: ArbacinFiUsulDin AsasTaqdis CismatAnbiya Ictiqadat MacalimUsulDin QadaWaQadar
0631SayfDinAmidi: GhayatMaram AbkarAfkar
0756CadudDinIji: Mawaqif
0792IbnCumarTaftazani: SharhMaqasid SharhCaqaid
0816IbnMuhammadSharifJurjani: SharhMawaqif
""",
    "Sufism and ethics": """
0142IbnMuqaffac: *
0243HarithMuhasibi: -FahmQuran -Makasib
0255Jahiz: TahdhibAkhlaq
0298Junayd: *
0320HakimTirmidhi: -NawadirUsul -Manhiyyat
0366IbnCabdJabbarNiffari: *
0378AbuNasrSarraj: *
0380AbuBakrKalabadhi: TacarrufLiMadhhabAhlTasawwuf
0386AbuTalibMakki: *
0412Sulami: AdabSuhba CuyubNafs Futuwwa TabaqatSufiyya Wasiyya DhikrNiswaMutacabbidat Samac
0450AbuHasanMawardi: AdabDunyaWaDin AmthalWaHikam AdabWazir TashilNazar DurarSuluk
0465IbnHawazinQushayri: RisalaQushayriyya NahwQulub
0481AnsariHarawi: ManazilSairin
0502RaghibIsbahani: DharicaFiMakarimSharica TafsilNashatayn
0505Ghazali: IhyaCulumDin BidayatHidaya KimiyaSacada MishkatAnwar AsnafMaghrurin MajmucatRasail SirrCalamin
0638IbnCarabi: -Tafsir
0669IbnSabcin: *
0669IbnSabcinMursi: *
0673AbuMacaliQunawi: *
0709IbnCataAllahIskandari: *
0805CabdKarimJili: *
1209MuhammadMahdiNaraqi: JamicSacadat
""",
    "Sources on the translators": """
0259HunaynIbnIshaq: RisalaFiMaTurjima
0384IbnJuljul: *
0385IbnNadim: *
0565IbnFunduqBayhaqi: TatimmatSiwanHikma
0646IbnQifti: IkhbarCulama
0668IbnAbiUsaybica: *
"""}
# WHAT A TAG HAS WRONGLY, or what belongs to a shelf not taken yet.
MISPLACED = set("""0230IbnSacd.TarjamatHasan 0230IbnSacd.TarjamatHusayn
0384IbnCimranMarzubani.AkhbarSayyidHimyari 1211KazimUzri.DiwanUzri
1225IbnNasirNajdi.FawakihCidhab 0337QudamaIbnJacfar.NaqdShicr
0487AbuCubaydBakri.SimtLaaliFiSharhAmali 0984BadrDinGhazzi.MatalicBadriya
0845Maqrizi.Mawaciz 0911Samhudi.WafaWafa 0300IbnKhurdadhbih.MukhtarMinKitabLahw
0500Sinjari.TaysirWusul 0505Ghazali.SirrCalamin 0642IbnMinfakh.RaddIctiradat
0893Manawi.TahqiqWusul 0281IbnAbiDunya.Ahwal 1008DawudAntaki.TazyinAswaq""".split())
TAGS = (("Medicine", r"tibb|medic|\u0627\u0644\u0637\u0628(?!\u0642)|\u0627\u0644\u0639\u0644\u0648\u0645 \u0648\u0627\u0644\u0637\u0628"),
        ("Theology", r"caqaid|milal|\u0639\u0642\u0627\u0626\u062f|\u0639\u0642\u064a\u062f\u0629|kalam|theolog|caqida|\u0627\u0644\u0641\u0631\u0642"),
        ("Sciences", r"geogr|astron|mathem|jughraf|buldan|\u0628\u0644\u062f\u0627\u0646|natural"))
# AND WHAT MAKES A BOOK one of law, tradition, history or the Quran after all.
OTHER = re.compile(
    "hadith|\u062d\u062f\u064a\u062b|ajza|\u0627\u0644\u0623\u062c\u0632\u0627\u0621|fiqh|fatawa|\u0641\u0642\u0647|"
    "\u0641\u062a\u0627\u0648\u0649|_USUL|MUSTALAH|tarikh|tarajim|tabaqat|histor|\u062a\u0631\u0627\u062c\u0645|"
    "\u062a\u0627\u0631\u064a\u062e|biograph|\u0637\u0628\u0642\u0627\u062a|\u0627\u0644\u0631\u062c\u0627\u0644|_RIJAL|"
    "SIRA\\b|\u0627\u0644\u0633\u064a\u0631\u0629|ANSAB|\u0623\u0646\u0633\u0627\u0628|_MASAIL|MAKHTUTAT|_AHKAM|law\\b|"
    "\u0627\u0644\u062a\u062e\u0631\u064a\u062c|\u0627\u0644\u0645\u0633\u0627\u0646\u064a\u062f|\u0627\u0644\u0633\u0646\u0646|"
    "quran|tafsir|\u062a\u0641\u0633\u064a\u0631|\u062a\u0641\u0627\u0633\u064a\u0631|\u0642\u0631\u0622\u0646", re.I)
# NO SUBJECT: where an author was born, or how the file was made.
ABOUT = re.compile(r"(born|died|resided|visited)@|CENT\d|GAL@(period|nodata|\d)")

LETTERS = dict(zip("\u0628\u062a\u062b\u062c\u062d\u062e\u062f\u0630\u0631\u0632\u0633\u0634\u0635\u0636\u0637\u0638"
                   "\u0639\u063a\u0641\u0642\u0643\u0644\u0645\u0646\u0647",
                   "b t \u1e6f \u01e7 \u1e25 \u1e2b d \u1e0f r z s \u0161 \u1e63 \u1e0d \u1e6d \u1e93 \u02bf \u0121 f q k l m n h".split()))
PLAIN = dict(zip("\u0628\u062a\u062b\u062c\u062d\u062e\u062f\u0630\u0631\u0632\u0633\u0634\u0635\u0636\u0637\u0638"
                 "\u0639\u063a\u0641\u0642\u0643\u0644\u0645\u0646\u0647",
                 "b t th j h kh d dh r z s sh s d t z c gh f q k l m n h".split()))


def align(plain, arabic):
    """PLAIN, a word as OpenITI's names have it, with the letters of ARABIC.

    `Falasifa' and the Arabic word give `falasifa' its long vowels and its dots.
    None where the two are not the same word."""
    arabic = "".join(c for c in unicodedata.normalize("NFC", arabic)
                     if not unicodedata.combining(c) and c != "\u0640")
    plain, out, i = plain.lower(), "", 0
    for at, c in enumerate(arabic):
        last = at == len(arabic) - 1
        if c in PLAIN:
            # THE SHORT VOWEL before it, which Arabic does not write.
            if i < len(plain) and plain[i] in "aiu" and not plain.startswith(PLAIN[c], i):
                out, i = out + plain[i], i + 1
            if not plain.startswith(PLAIN[c], i):
                return None
            i += len(PLAIN[c])
            out += LETTERS[c]
            # DOUBLED, written once.
            if plain.startswith(PLAIN[c], i) and arabic[at + 1:at + 2] != c:
                i += len(PLAIN[c])
                out += LETTERS[c]
        elif c in "\u0627\u0649\u0622":
            if at == 0 or plain[i:i + 1] != "a":
                if at and i >= len(plain):
                    continue
                if plain[i:i + 1] not in tuple("aiu"):
                    return None
                out += "\u0101" if c == "\u0622" else plain[i]
            else:
                out += "\u0101"
            i += 1
        elif c in "\u0623\u0625\u0621\u0626\u0624":
            out += "" if at == 0 else "\u02be"
            if plain[i:i + 1] in tuple("aiu") and at == 0:
                out, i = out + plain[i], i + 1
        elif c == "\u0629":
            if plain[i:i + 1] == "a":
                out, i = out + "a", i + 1
            if plain[i:i + 1] == "t":
                out, i = out + "t", i + 1
        elif c in "\u0648\u064a":
            long, short, glide = ("\u016b", "u", "w") if c == "\u0648" else ("\u012b", "i", "y")
            if plain[i:i + 1] == short and plain[i + 1:i + 2] != glide:
                out, i = out + long, i + 1
            else:
                if plain[i:i + 1] in tuple("aiu"):
                    out, i = out + plain[i], i + 1
                if plain[i:i + 1] != glide:
                    return None
                out, i = out + glide, i + 1
                if plain[i:i + 1] == glide:
                    out, i = out + glide, i + 1
    while i < len(plain) and plain[i] in "aiu":
        out, i = out + plain[i], i + 1
    return out if i == len(plain) else None


# AUTHORS AS THEY ARE KNOWN, where OpenITI has another name or several.
KNOWN = {
    "0260IbnSahlTabari": "\u02bfAl\u012b ibn Sahl al-\u1e6cabar\u012b",
    "0324Ashcari": "al-A\u0161\u02bfar\u012b",
    "0387KatibKhwarizmi": "al-K\u0101tib al-\u1e2aw\u0101rizm\u012b",
    "0403AbuCabdAllahHalimi": "al-\u1e24al\u012bm\u012b",
    "0465IbnHawazinQushayri": "al-Qu\u0161ayr\u012b",
    "0470IbnAbiSadiqNisaburi": "Ibn Ab\u012b \u1e62\u0101diq al-N\u012bs\u0101b\u016br\u012b",
    "0478ImamHaramaynJuwayni": "al-\u01e6uwayn\u012b",
    "0502RaghibIsbahani": "al-R\u0101\u0121ib al-I\u1e63fah\u0101n\u012b",
    "0521IbnMuhammadBatalyawsi": "Ibn al-S\u012bd al-Ba\u1e6dalyaws\u012b",
    "0538JarAllahZamakhshari": "al-Zama\u1e2b\u0161ar\u012b",
    "0570IbnYahyaSamawalMaghribi": "al-Samaw\u02beal al-Ma\u0121rib\u012b",
    "0590IbnNasrJalalDinShayzari": "al-\u0160ayzar\u012b",
    "0625AbuMuhammadIbnRushd": "Ab\u016b Mu\u1e25ammad ibn Ru\u0161d",
    "0626YaqutHamawi": "Y\u0101q\u016bt al-\u1e24amaw\u012b",
    "0646IbnNamawarKhunaji": "al-\u1e2a\u016bna\u01e7\u012b",
    "0683IbnMansurIbnKammuna": "Ibn Kamm\u016bna",
    "0685IbnCibri": "Ibn al-\u02bfIbr\u012b (Barhebraeus)",
    "0711IbnManzurIfriqi": "Ibn Man\u1e93\u016br",
    "0732AbuFida": "Ab\u016b al-Fid\u0101\u02be",
    "0739SafiDinHanbali": "\u1e62af\u012b al-D\u012bn al-\u1e24anbal\u012b",
    "0774IbnKathir": "Ibn Ka\u1e6f\u012br",
    "0774IbnMuhammadShamsDinIbnMawsili": "Ibn al-Maw\u1e63il\u012b",
    "0786IbnMuhammadBabarti": "al-B\u0101bart\u012b",
    "0792IbnCumarTaftazani": "al-Taft\u0101z\u0101n\u012b",
    "0792SadrDinIbnAbiCizzAdhraci": "Ibn Ab\u012b al-\u02bfIzz",
    "0795IbnRajabHanbali": "Ibn Ra\u01e7ab",
    "0816IbnMuhammadSharifJurjani": "al-\u0160ar\u012bf al-\u01e6ur\u01e7\u0101n\u012b",
    "0911Suyuti": "al-Suy\u016b\u1e6d\u012b",
    "1158IbnCaliFaruqiTahanawi": "al-Tah\u0101naw\u012b",
    "1206IbnCabdWahhab": "Ibn \u02bfAbd al-Wahh\u0101b",
    "0142IbnMuqaffac": "Ibn al-Muqaffa\u02bf", "0313IbnZakariyyaRazi": "Ab\u016b Bakr al-R\u0101z\u012b",
    "0428IbnSina": "Ibn S\u012bn\u0101", "0595IbnRushdHafid": "Ibn Ru\u0161d",
    "0259HunaynIbnIshaq": "\u1e24unayn ibn Is\u1e25\u0101q", "0505Ghazali": "al-\u0120az\u0101l\u012b",
    "0375IkhwanSafa": "I\u1e2bw\u0101n al-\u1e62af\u0101\u02be", "0421Miskawayh": "Miskawayh",
    "0751IbnQayyimJawziyya": "Ibn Qayyim al-\u01e6awziyyah", "0440AbuRayhanBiruni": "al-B\u012br\u016bn\u012b",
    "0606FakhrDinRazi": "Fa\u1e2br al-D\u012bn al-R\u0101z\u012b", "0638IbnCarabi": "Ibn \u02bfArab\u012b",
    "0381MuhammadIbnYusufCamiri": "al-\u02bf\u0100mir\u012b", "0533IbnBajja": "Ibn B\u0101\u01e7\u01e7ah",
    "0581IbnTufayl": "Ibn \u1e6cufayl", "0255Jahiz": "al-\u01e6\u0101\u1e25i\u1e93",
    "0672NasirDinTusi": "Na\u1e63\u012br al-D\u012bn al-\u1e6c\u016bs\u012b",
    "0673AbuMacaliQunawi": "\u1e62adr al-D\u012bn al-Q\u016bnaw\u012b",
    "1050SadrDinShirazi": "Mull\u0101 \u1e62adr\u0101", "0430IbnHaytham": "Ibn al-Hay\u1e6fam",
    "0385IbnNadim": "Ibn al-Nad\u012bm", "0646IbnQifti": "al-Qif\u1e6d\u012b",
    "0668IbnAbiUsaybica": "Ibn Ab\u012b U\u1e63aybi\u02bfah", "0384IbnJuljul": "Ibn \u01e6ul\u01e7ul",
    "0460IbnButlan": "Ibn Bu\u1e6dl\u0101n", "0601MusaIbnMaymun": "M\u016bs\u0101 ibn Maym\u016bn (Maimonides)",
    "0646IbnBaytarAndalusi": "Ibn al-Bay\u1e6d\u0101r", "0687IbnNafis": "Ibn al-Naf\u012bs",
    "0687PseudoIbnNafis": "ps-Ibn al-Naf\u012bs", "0685IbnQuffKaraki": "Ibn al-Quff",
    "0456IbnHazm": "Ibn \u1e24azm", "0728IbnTaymiyya": "Ibn Taymiyyah",
    "0548Shahrastani": "al-\u0160ahrast\u0101n\u012b", "0243HarithMuhasibi": "al-Mu\u1e25\u0101sib\u012b",
    "0175Anonymous": "Anon.", "0300Anonymous": "Anon.", "0430AbuNucaymIsbahani": "Ab\u016b Nu\u02bfaym al-I\u1e63bah\u0101n\u012b"}
# TITLES that OpenITI has in Latin letters alone.
TITLED = {
    "0259HunaynIbnIshaq.TafsirJalinusLiFusulAbuqrat":
        "Tafs\u012br \u01e6\u0101l\u012bn\u016bs li-fu\u1e63\u016bl Abuqr\u0101\u1e6d",
    "0273AbuMacsharBalkhi.MilalWaDuwal":
        "al-Milal wa-l-duwal",
    "0273AbuMacsharBalkhi.MudkhalKabir":
        "al-Mud\u1e2bal al-kab\u012br",
    "0313IbnZakariyyaRazi.FimaBacdTabica":
        "F\u012b m\u0101 ba\u02bfd al-\u1e6dab\u012b\u02bfa",
    "0313IbnZakariyyaRazi.SiraFalsafiyya":
        "al-S\u012bra al-falsafiyya",
    "0313IbnZakariyyaRazi.TibbRuhani":
        "al-\u1e6cibb al-r\u016b\u1e25\u0101n\u012b",
    "0375IkhwanSafa.JamicatJamica":
        "\u01e6\u0101mi\u02bfat al-\u01e7\u0101mi\u02bfa",
    "0375IkhwanSafa.JamicatJamicaBohra":
        "Ris\u0101lat al-\u01e7\u0101mi\u02bfa (al-\u01e6\u0101mi\u02bfa)",
    "0380Qabisi.MudkhalAhkamNujum":
        "al-Mud\u1e2bal il\u0101 \u1e63in\u0101\u02bfat a\u1e25k\u0101m al-nu\u01e7\u016bm",
    "0381MuhammadIbnYusufCamiri.SacadaWaIscad":
        "al-Sa\u02bf\u0101da wa-l-is\u02bf\u0101d",
    "0403AbuBakrBaqillani.IcjazQuran":
        "I\u02bf\u01e7\u0101z al-Qur\u02be\u0101n",
    "0412Sulami.DhikrNiswaMutacabbidat":
        "\u1e0eikr al-niswa al-muta\u02bfabbid\u0101t",
    "0415QadiCabdJabbar.SharhUsulKhamsa":
        "\u0160ar\u1e25 al-u\u1e63\u016bl al-\u1e2bamsa",
    "0421Miskawayh.HawamilWaShawamil":
        "al-Haw\u0101mil wa-l-\u0161aw\u0101mil",
    "0440AbuRayhanBiruni.TahqiqMaLilHind":
        "Ta\u1e25q\u012bq m\u0101 li-l-Hind",
    "0505Ghazali.MahkNazar":
        "Mi\u1e25akk al-na\u1e93ar",
    "0505Ghazali.Tahafut":
        "Tah\u0101fut al-fal\u0101sifa",
    "0581IbnTufayl.HayyIbnYaqzan":
        "\u1e24ayy ibn Yaq\u1e93\u0101n",
    "0606FakhrDinRazi.ArbacinFiUsulDin":
        "al-Arba\u02bf\u012bn f\u012b u\u1e63\u016bl al-d\u012bn",
    "0606FakhrDinRazi.MatalibCaliya":
        "al-Ma\u1e6d\u0101lib al-\u02bf\u0101liya",
    "0606FakhrDinRazi.QadaWaQadar":
        "al-Qa\u1e0d\u0101\u02be wa-l-qadar",
    "0629CabdLatifBaghdadi.IfadaWaIctibar":
        "al-If\u0101da wa-l-i\u02bftib\u0101r",
    "0631SayfDinAmidi.AbkarAfkar":
        "Abk\u0101r al-afk\u0101r",
    "0646IbnBaytarAndalusi.JamicLiMufradat":
        "al-\u01e6\u0101mi\u02bf li-mufrad\u0101t al-adwiya wa-l-a\u0121\u1e0fiya",
    "0646IbnQifti.IkhbarCulama":
        "I\u1e2bb\u0101r al-\u02bfulam\u0101\u02be bi-a\u1e2bb\u0101r al-\u1e25ukam\u0101\u02be",
    "0672NasirDinTusi.TafsirIsharat":
        "\u0160ar\u1e25 al-I\u0161\u0101r\u0101t wa-l-tanb\u012bh\u0101t",
    "0672NasirDinTusi.TahrirMajisti":
        "Ta\u1e25r\u012br al-Ma\u01e7is\u1e6d\u012b",
    "1050SadrDinShirazi.HikmaMutacaliya":
        "al-\u1e24ikma al-muta\u02bf\u0101liya f\u012b l-asf\u0101r al-\u02bfaqliyya",
    "1050SadrDinShirazi.MabdaWaMacad":
        "al-Mabda\u02be wa-l-ma\u02bf\u0101d",
    "0243YuhannaIbnMasawayh.NawadirTibbiyya": "al-Naw\u0101dir al-\u1e6dibbiyya",
    "0460IbnButlan.DacwatAtibba": "Da\u02bfwat al-a\u1e6dibb\u0101\u02be",
    "0400AbuQasimZahrawi.Tasrif": "al-Ta\u1e63r\u012bf",
    "0375IkhwanSafa.Rasail": "Ras\u0101\u02beil I\u1e2bw\u0101n al-\u1e62af\u0101\u02be",
    "0259HunaynIbnIshaq.RisalaFiMaTurjima": "Ris\u0101la f\u012b m\u0101 tur\u01e7ima min kutub \u01e6\u0101l\u012bn\u016bs",
    "0175Anonymous.SharhAfladhinushLiFusulAbuqrat": "\u0160ar\u1e25 Afl\u0101\u1e0fiy\u016bs li-fu\u1e63\u016bl Abuqr\u0101\u1e6d",
    "1008DawudAntaki.TadhkiratUliAlbab": "Ta\u1e0fkirat \u016bl\u012b l-alb\u0101b"}
# WHAT IS A NAME within a title.
NAMES = ("abuqr\u0101\u1e6d", "\u01e7\u0101l\u012bn\u016bs", "aris\u1e6d", "afl\u0101\u1e6d\u016bn", "ya\u02bfq\u016bb", "baydaw")

PARTICLES = ("wa", "fi", "min", "ila", "can", "cala", "li", "bi", "al", "la", "ma", "bayna")
SMALL = {"ibn": "ibn", "abu": "Ab\u016b", "fi": "f\u012b", "cala": "\u02bfal\u0101", "can": "\u02bfan",
         "ila": "il\u0101", "ma": "m\u0101", "la": "l\u0101", "wa": "wa-", "li": "li-",
         "bi": "bi-", "min": "min", "bayna": "bayna", "din": "al-D\u012bn",
         "cabd": "\u02bfAbd", "allah": "All\u0101h"}


# THE SAME LETTERS AS OPENITI WRITES THEM, for a word Arabic does not help with.
TWO = (("sh", "\u0161"), ("kh", "\u1e2b"), ("dh", "\u1e0f"), ("th", "\u1e6f"), ("gh", "\u0121"),
       ("j", "\u01e7"))


def plain(word):
    """WORD of OpenITI's names in the letters the titles have."""
    word = ("\u02bf" + word[1:] if word[0] == "C" else word).lower()
    for two, one in TWO:
        word = word.replace(two, one)
    return word


def name_of(camel, arabic, title):
    """CAMEL, `MaqasidFalasifa', in the letters of ARABIC and with its articles."""
    words = re.findall(r"[A-Z][a-z]*", camel)
    written = re.findall("[\u0621-\u064a]+", unicodedata.normalize("NFC", arabic))
    out, from_ = "", 0
    for word in words:
        small = SMALL.get(word.lower())
        if small and (word.lower() in PARTICLES or not title):
            out += small + ("" if small.endswith("-") else " ")
            continue
        found = None
        for at in range(from_, len(written)):
            for prefix in ("", "\u0627\u0644", "\u0648\u0627\u0644", "\u0644\u0644", "\u0628\u0627\u0644", "\u0648", "\u0644", "\u0628"):
                if written[at].startswith(prefix):
                    said = align(word, written[at][len(prefix):])
                    if said:
                        found = said, prefix.endswith("\u0644") and prefix != "\u0644"
                        from_ = at + 1
                        break
            if found:
                break
        said, article = found or (plain(word), False)
        said = re.sub("^c(?=[aiu])", "\u02bf", said)
        if not title or not out:
            at = 1 if said[0] in "\u02bf\u02be" else 0
            said = said[:at] + said[at:at + 1].upper() + said[at + 1:]
        out += ("al-" if article else "") + said + " "
    out = re.sub("(f\u012b|m\u0101|il\u0101|al\u0101|ab\u016b|wa-|bi-|li-) ?al-", r"\1 l-",
                 out.strip().replace("- ", "-"), flags=re.I).replace("- l-", "-l-")
    out = re.sub("(?<=[a-z\u0101\u012b\u016b])c|c(?=[a-z\u0101\u012b\u016b])", "\u02bf", out)
    for name in NAMES:
        out = out.replace(name, name.capitalize())
    return out if title or out.startswith("al-") else out[:1].upper() + out[1:]


def known_as(row, known={}):
    """The author of ROW, the same for all the works of one."""
    who = row["book"].split(".")[0]
    if who not in known:
        shown = row["author_lat_shuhra"].split(" :: ")[0].split(",")[0].strip()
        for one, other in (("\u0167", ""), ("\u00e1", "\u0101"), ("J", "\u01e6"), ("j", "\u01e7"), (" b. ", " ibn "),
                           ("\u1ea1\u0304", "\u0101")):
            shown = shown.replace(one, other)
        shown = re.sub("^A[l\u1e37]-", "al-", shown)
        known[who] = KNOWN.get(who) or shown or name_of(
            re.sub("^[0-9]+", "", who), " ".join(row["author_ar"].split(" :: ")), False)
    return known[who]


def head_of(century):
    """The commit the repository of CENTURY is at, or None if it is not public."""
    said = subprocess.run(
        ["git", "ls-remote", "https://github.com/OpenITI/%s" % century, "HEAD"],
        capture_output=True, text=True, stdin=subprocess.DEVNULL,
        env=dict(os.environ, GIT_TERMINAL_PROMPT="0")).stdout.split()
    return said[0] if said else None


def is_there(url):
    """Whether the file at URL is: the list of them has some that are not."""
    try:
        with urllib.request.urlopen(urllib.request.Request(
                url, method="HEAD", headers={"User-Agent": "classicist-suite"}), timeout=40):
            return True
    except urllib.error.HTTPError as problem:
        if problem.code == 404:
            return False
        raise


def main():
    csv.field_size_limit(10 ** 9)
    with open(sys.argv[1], encoding="utf-8-sig") as file:
        rows = [row for row in csv.DictReader(file, delimiter="\t")
                if row["status"] == "pri" and row["uncorrected_OCR"] != "True"
                and int(row["date"]) <= 1300]
    chosen, tagged, named = {}, {}, set()
    for subject, lines in CHOSEN.items():
        for line in lines.strip().split("\n"):
            who, books = line.split(": ")
            named.add(who)
            books = books.split()
            less = {b[1:] for b in books if b[0] == "-"}
            for row in rows:
                author, book = row["book"].split(".")
                if author == who and ((books[0] == "*" or less) and book not in less
                                      or book in books):
                    chosen.setdefault(row["book"], (subject, row))
    for row in rows:
        tags = [t for t in row["tags"].split(" :: ") if not ABOUT.match(t)]
        if row["book"] in chosen or any(OTHER.search(t) for t in tags):
            continue
        for subject, pattern in TAGS:
            if any(re.search(pattern, t, re.I) for t in tags):
                tagged[row["book"]] = subject, row
                break
    have = set(re.findall(r'^    \((\w+), "(\w+)\.', open(
        "graeco-arabic-index.py", encoding="utf-8").read(), re.M))
    four = {"KINDI": "0256IbnIshaqKindi", "FARABI": "0339AbuNasrFarabi",
            "AVICENNA": "0428IbnSina", "AVERROES": "0595IbnRushdHafid"}
    have = {four[who] + "." + book for who, book in have}
    kept = []
    for book, (subject, row) in sorted({**tagged, **chosen}.items(),
                                       key=lambda pair: (pair[1][0], pair[0])):
        who, what = book.split(".")
        if (book in have or book in MISPLACED
                # THE FOUR are chosen from by hand, and the translations are had.
                or who in four.values() and book not in chosen
                or "GRAR" in row["id"]):
            continue
        kept.append((book, subject, row, re.search(r"OpenITI/(\w+)/", row["url"])[1]))
    centuries = sorted({entry[3] for entry in kept})
    with ThreadPoolExecutor(8) as pool:
        commits = dict(zip(centuries, pool.map(head_of, centuries)))
    with ThreadPoolExecutor(8) as pool:
        there = list(pool.map(lambda entry: commits[entry[3]] and is_there(
            entry[2]["url"].replace("/master/", "/%s/" % commits[entry[3]])), kept))
    for (book, subject, row, century), found in zip(kept, there):
        if not found:
            print("not public: %s, %s" % (century, book), file=sys.stderr)
            continue
        who, what = book.split(".")
        arabic = row["title_ar"].split(" :: ")[0]
        print("\t".join((subject, century + "@" + commits[century],
                         row["url"].rsplit("/", 1)[1], known_as(row),
                         TITLED.get(book) or name_of(what, arabic, True), arabic.strip(),
                         re.sub(r"\D", "", row["tok_length"]))))


if __name__ == "__main__":
    main()
