#!/usr/bin/env python3
"""Bring the App Store description up to 2.0 in every locale.

Reads a listing dump (scripts/asc_dump.py) and writes the full store copy,
with the corrected description, to one JSON file for review:

    python3 scripts/store_description_2_0.py <dump.json> <out.json>

Changes: the app is NAS Calculator, QNAP is the sixth system (in the intro,
the systems bullet, the bay range and the trademark notes), and the iPhone Duo
bullet about info opening in place of the inputs is gone (not true of 2.0).
Nothing is sent anywhere; scripts/asc_release.py applies the result.
"""
import json
import re
import sys

LIMIT = 4000

# locale: (old name, intro list, (systems old, new), (count old, new), (bays old, new), Lime sentence start, QNAP note)
EDITS = {
    "en-US": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
              ("6; Unraid", "6; QNAP on QTS or QuTS hero; Unraid"), ("Five systems", "Six systems"),
              ("up to 30 for Unraid", "up to 30 for QNAP, Unraid"), "Not affiliated with or endorsed by Lime",
              "Not affiliated with or endorsed by QNAP Systems, Inc. QNAP, QTS and QuTS hero are trademarks of QNAP Systems, Inc."),
    "de-DE": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
              ("6; Unraid", "6; QNAP mit QTS oder QuTS hero; Unraid"), ("Fünf Systeme", "Sechs Systeme"),
              ("bis zu 30 für Unraid", "bis zu 30 für QNAP, Unraid"), "Steht in keiner Verbindung zu Lime",
              "Steht in keiner Verbindung zu QNAP Systems, Inc. und wird von QNAP Systems, Inc. weder unterstützt noch empfohlen. QNAP, QTS und QuTS hero sind Marken von QNAP Systems, Inc."),
    "es-ES": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
              ("6; Unraid", "6; QNAP con QTS o QuTS hero; Unraid"), ("Cinco sistemas", "Seis sistemas"),
              ("hasta 30 para Unraid", "hasta 30 para QNAP, Unraid"), "Sin afiliación ni respaldo de Lime",
              "Sin afiliación ni respaldo de QNAP Systems, Inc. QNAP, QTS y QuTS hero son marcas comerciales de QNAP Systems, Inc."),
    "fr-FR": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
              ("6 ; Unraid", "6 ; QNAP sous QTS ou QuTS hero ; Unraid"), ("Cinq systèmes", "Six systèmes"),
              ("jusqu’à 30 pour Unraid", "jusqu’à 30 pour QNAP, Unraid"), "Non affilié à Lime",
              "Non affilié à QNAP Systems, Inc. ni approuvé par elle. QNAP, QTS et QuTS hero sont des marques de QNAP Systems, Inc."),
    "it": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
           ("6; Unraid", "6; QNAP con QTS o QuTS hero; Unraid"), ("Cinque sistemi", "Sei sistemi"),
           ("fino a 30 per Unraid", "fino a 30 per QNAP, Unraid"), "Non affiliato né approvato da Lime",
           "Non affiliato né approvato da QNAP Systems, Inc. QNAP, QTS e QuTS hero sono marchi di QNAP Systems, Inc."),
    "ja": ("RAID Calculator", ("Synology、Unraid", "Synology、QNAP、Unraid"),
           ("RAID 1/5/6、Unraid", "RAID 1/5/6、QNAP（QTS、QuTS hero）、Unraid"), ("5つのシステム", "6つのシステム"),
           ("ベイ、Unraid", "ベイ、QNAP、Unraid"), "Lime Technology, Inc.とは",
           "QNAP Systems, Inc.とは提携しておらず、同社の承認も受けていません。QNAP、QTSおよびQuTS heroはQNAP Systems, Inc.の商標です。"),
    "ko": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
           ("RAID 1/5/6, Unraid", "RAID 1/5/6, QNAP(QTS, QuTS hero), Unraid"), ("다섯 가지 시스템", "여섯 가지 시스템"),
           ("2~12베이, Unraid", "2~12베이, QNAP, Unraid"), "Lime Technology, Inc.와",
           "QNAP Systems, Inc.와 제휴 관계가 없으며 QNAP Systems, Inc.의 승인을 받지 않았습니다. QNAP, QTS 및 QuTS hero는 QNAP Systems, Inc.의 상표입니다."),
    "pt-BR": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
              ("6; Unraid", "6; QNAP com QTS ou QuTS hero; Unraid"), ("Cinco sistemas", "Seis sistemas"),
              ("até 30 para Unraid", "até 30 para QNAP, Unraid"), "Não afiliado à Lime",
              "Não afiliado à QNAP Systems, Inc. nem endossado por ela. QNAP, QTS e QuTS hero são marcas comerciais da QNAP Systems, Inc."),
    "ru": ("RAID Calculator", ("Synology, Unraid", "Synology, QNAP, Unraid"),
           ("6; Unraid", "6; QNAP на QTS или QuTS hero; Unraid"), ("Пять систем", "Шесть систем"),
           ("до 30 для Unraid", "до 30 для QNAP, Unraid"), "Приложение не связано с компанией Lime",
           "Приложение не связано с компанией QNAP Systems, Inc. и не одобрено ею. QNAP, QTS и QuTS hero являются товарными знаками QNAP Systems, Inc."),
    "zh-Hans": ("RAID 计算器", ("Synology、Unraid", "Synology、QNAP、Unraid"),
                ("6；Unraid", "6；QNAP（QTS 或 QuTS hero）；Unraid"), ("五种系统", "六种系统"),
                ("盘位，Unraid", "盘位，QNAP、Unraid"), "本 App 与 Lime",
                "本 App 与 QNAP Systems, Inc. 无关联，亦未获其认可。QNAP、QTS 和 QuTS hero 是 QNAP Systems, Inc. 的商标。"),
    "zh-Hant": ("RAID 計算機", ("Synology、Unraid", "Synology、QNAP、Unraid"),
                ("6；Unraid", "6；QNAP（QTS 或 QuTS hero）；Unraid"), ("五種系統", "六種系統"),
                ("硬碟槽，Unraid", "硬碟槽，QNAP、Unraid"), "本 App 與 Lime",
                "本 App 與 QNAP Systems, Inc. 無任何關係，亦未獲其認可。QNAP、QTS 和 QuTS hero 是 QNAP Systems, Inc. 的商標。"),
}
EDITS["es-MX"] = EDITS["es-ES"]

# Extra trims for the locales that would pass 4,000 characters: (old, new).
# The spelled-out language list gives way to a count; the store lists them anyway.
TRIMS = {
    "de-DE": [("Englisch, Spanisch, Französisch, Italienisch, Japanisch, Deutsch, Traditionelles und Vereinfachtes Chinesisch, Koreanisch, Brasilianisches Portugiesisch und Russisch", "In elf Sprachen")],
    "fr-FR": [("Anglais, espagnol, français, italien, japonais, allemand, chinois traditionnel et simplifié, coréen, portugais du Brésil et russe", "En onze langues")],
    "it": [("Inglese, spagnolo, francese, italiano, giapponese, tedesco, cinese tradizionale e semplificato, coreano, portoghese brasiliano e russo", "In undici lingue")],
    "pt-BR": [("Inglês, espanhol, francês, italiano, japonês, alemão, chinês tradicional, chinês simplificado, coreano, português do Brasil e russo", "Em onze idiomas")],
    "ru": [("Английский, испанский, французский, итальянский, японский, немецкий, китайский (традиционный и упрощённый), корейский, бразильский португальский и русский", "На одиннадцати языках")],
}


def once(text: str, old: str, new: str, locale: str) -> str:
    if text.count(old) != 1:
        sys.exit(f"{locale}: expected one {old!r}, found {text.count(old)}")
    return text.replace(old, new)


def fix(locale: str, text: str) -> str:
    name, intro, systems, count, bays, lime, qnap = EDITS[locale]
    text = once(text, name, "NAS Calculator", locale)
    if intro[0] not in text:
        sys.exit(f"{locale}: no intro list")
    text = text.replace(intro[0], intro[1], 1)
    for old, new in (systems, count, bays):
        text = once(text, old, new, locale)
    duo = list(re.finditer(r"• [^•\n]*Duo[^•\n]*\n?", text))
    if len(duo) != 2:
        sys.exit(f"{locale}: expected two Duo bullets, found {len(duo)}")
    text = text[:duo[1].start()] + text[duo[1].end():]
    at = text.index(lime)
    gap = text[len(text[:at].rstrip()):at]
    text = text[:at] + qnap + gap + text[at:]
    for old, new in TRIMS.get(locale, ()):
        text = once(text, old, new, locale)
    return text


def main() -> None:
    src, out = sys.argv[1:3]
    with open(src, encoding="utf-8") as f:
        listing = json.load(f)
    over = False
    for locale, copy in sorted(listing.items()):
        before = copy["description"]
        copy["description"] = fix(locale, before)
        n = len(copy["description"])
        over |= n > LIMIT
        print(f"{locale:8} {len(before):5} -> {n:5}{'  OVER' if n > LIMIT else ''}")
    with open(out, "w", encoding="utf-8") as f:
        json.dump(listing, f, ensure_ascii=False, indent=2)
        f.write("\n")
    if over:
        sys.exit("error: a description is over 4,000 characters")


if __name__ == "__main__":
    main()
