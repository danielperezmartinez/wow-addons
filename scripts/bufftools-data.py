#!/usr/bin/env python3
"""Generates addons/BuffTools/Data.lua from the game's own tables.

Forever keeps classic spell IDs next to new ones, and the aura filters match exact
IDs, so every rank has to be listed. The tables come from https://wago.tools (public,
read only). Run it again after a patch, with the new build:

    scripts/bufftools-data.py 1.60.1.71619

Only the standard library is needed. Downloads go to a temporary folder.
"""
import collections
import csv
import pathlib
import re
import sys
import tempfile
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "addons" / "BuffTools" / "Data.lua"
CLASS_MASK = {
    "WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16,
    "SHAMAN": 64, "MAGE": 128, "WARLOCK": 256, "DRUID": 1024,
}

# key, class, spell names (or IDs, when several classes share the name), options. Options:
#   label  Spanish name for a family of equivalent spells (otherwise the client's name)
#   party  reaches only the caster's own party, also in a raid
#   aura   the buff is not the spell the caster learns (totems, pets, passive auras)
#   own    (TRACK) only the player can put it on themselves
#   spell  (TRACK) spell the player must know, when the buff is another one; also the icon
HEALS = [
    ("renew", "PRIEST", ["Renew", "Lightwell Renew"]),
    ("mending", "PRIEST", ["Prayer of Mending"]),
    ("pwshield", "PRIEST", ["Power Word: Shield"]),
    ("rejuvenation", "DRUID", ["Rejuvenation"]),
    ("regrowth", "DRUID", ["Regrowth"]),
    ("lifebloom", "DRUID", ["Lifebloom"]),
    ("wildgrowth", "DRUID", ["Wild Growth"]),
    ("tranquility", "DRUID", ["Tranquility"]),
    ("riptide", "SHAMAN", ["Riptide"]),
    ("earthshield", "SHAMAN", ["Earth Shield"]),
    ("healingrain", "SHAMAN", ["Healing Rain"]),
    ("healingstream", "SHAMAN", ["Healing Stream"]),
    ("flashoflight", "PALADIN", ["Flash of Light"]),
    ("beacon", "PALADIN", ["Beacon of Light"]),
    ("sacredshield", "PALADIN", ["Sacred Shield"]),
    ("firstaid", None, ["First Aid"]),
]
GROUP = [
    ("intellect", "MAGE", ["Arcane Intellect", "Arcane Brilliance"]),
    ("fortitude", "PRIEST", ["Power Word: Fortitude", "Prayer of Fortitude"]),
    ("spirit", "PRIEST", ["Divine Spirit", "Prayer of Spirit"]),
    ("shadowprot", "PRIEST", ["Shadow Protection", "Prayer of Shadow Protection"]),
    ("fearward", "PRIEST", ["Fear Ward"]),
    ("mark", "DRUID", ["Mark of the Wild", "Gift of the Wild"]),
    ("thorns", "DRUID", ["Thorns"]),
    ("leader", "DRUID", ["Leader of the Pack"], {"party": 1, "aura": 1, "level": 40}),
    ("moonkin", "DRUID", ["Moonkin Aura"], {"party": 1, "aura": 1}),
    ("might", "PALADIN", ["Blessing of Might", "Greater Blessing of Might"], {"blessing": 1}),
    ("wisdom", "PALADIN", ["Blessing of Wisdom", "Greater Blessing of Wisdom"], {"blessing": 1}),
    ("kings", "PALADIN", ["Blessing of Kings", "Greater Blessing of Kings"], {"blessing": 1}),
    ("devotion", "PALADIN", ["Devotion Aura"], {"party": 1}),
    ("retribution", "PALADIN", ["Retribution Aura"], {"party": 1}),
    ("concentration", "PALADIN", ["Concentration Aura"], {"party": 1}),
    ("sanctity", "PALADIN", ["Sanctity Aura"], {"party": 1, "level": 30}),
    ("fireaura", "PALADIN", ["Fire Resistance Aura"], {"party": 1}),
    ("frostaura", "PALADIN", ["Frost Resistance Aura"], {"party": 1}),
    ("shadowaura", "PALADIN", ["Shadow Resistance Aura"], {"party": 1}),
    ("battleshout", "WARRIOR", ["Battle Shout"], {"party": 1}),
    ("commandingshout", "WARRIOR", ["Commanding Shout"], {"party": 1}),
    ("trueshot", "HUNTER", ["Trueshot Aura"], {"party": 1, "level": 25}),
    ("bloodpact", "WARLOCK", ["Blood Pact"], {"party": 1, "aura": 1, "level": 4}),
    ("breath", "WARLOCK", ["Unending Breath"]),
    ("invisibility", "WARLOCK", ["Detect Invisibility"]),
    ("strengthtotem", "SHAMAN", ["Strength of Earth"], {"party": 1, "aura": 1, "level": 10}),
    ("agilitytotem", "SHAMAN", ["Grace of Air"], {"party": 1, "aura": 1, "level": 42}),
    ("stoneskin", "SHAMAN", ["Stoneskin"], {"party": 1, "aura": 1, "level": 4}),
    ("manaspring", "SHAMAN", ["Mana Spring"], {"party": 1, "aura": 1, "level": 26}),
    ("windwall", "SHAMAN", ["Windwall"], {"party": 1, "aura": 1, "level": 36}),
    ("tranquilair", "SHAMAN", ["Tranquil Air"], {"party": 1, "aura": 1, "level": 50}),
    ("waterbreathing", "SHAMAN", ["Water Breathing"]),
    ("waterwalking", "SHAMAN", ["Water Walking"]),
    ("amplify", "MAGE", ["Amplify Magic"]),
    ("dampen", "MAGE", ["Dampen Magic"]),
]
OWN = [
    ("magearmor", "MAGE", ["Frost Armor", "Ice Armor", "Mage Armor", "Molten Armor"],
     {"label": "Armadura de mago (cualquiera)"}),
    ("icebarrier", "MAGE", ["Ice Barrier"]),
    ("manashield", "MAGE", ["Mana Shield"]),
    ("fireward", "MAGE", ["Fire Ward"]),
    ("frostward", "MAGE", ["Frost Ward"]),
    ("demonarmor", "WARLOCK", ["Demon Armor", "Demon Skin", "Fel Armor"],
     {"label": "Armadura de brujo (cualquiera)"}),
    ("shadowward", "WARLOCK", ["Shadow Ward"]),
    ("innerfire", "PRIEST", ["Inner Fire"]),
    ("shadowform", "PRIEST", ["Shadowform"]),
    ("touchweakness", "PRIEST", ["Touch of Weakness"]),
    ("shadowguard", "PRIEST", ["Shadowguard"]),
    ("naturesgrasp", "DRUID", ["Nature's Grasp"]),
    ("barkskin", "DRUID", ["Barkskin"]),
    ("seal", "PALADIN", ["Seal of Righteousness", "Seal of the Crusader", "Seal of Command",
                         "Seal of Fury", "Seal of Justice", "Seal of Light", "Seal of Wisdom",
                         "Seal of Martyrdom"], {"label": "Sello (cualquiera)"}),
    ("righteousfury", "PALADIN", ["Righteous Fury"]),
    ("shamanshield", "SHAMAN", ["Lightning Shield", "Water Shield"],
     {"label": "Escudo de chamán (cualquiera)"}),
    ("aspect", "HUNTER", ["Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah",
                          "Aspect of the Beast", "Aspect of the Viper", "Aspect of the Falcon",
                          "Aspect of the Pack", "Aspect of the Wild"],
     {"label": "Aspecto (cualquiera)"}),
    ("rapidfire", "HUNTER", ["Rapid Fire"]),
    ("slicedice", "ROGUE", ["Slice and Dice"]),
    ("evasion", "ROGUE", ["Evasion"]),
    ("shieldwall", "WARRIOR", ["Shield Wall"]),
    ("berserkerrage", "WARRIOR", ["Berserker Rage"]),
]
# Short buffs, procs and cooldowns: only offered for the player's own strip. Outside it they
# stay with "everything else".
OWN_AURA = {"own": 1, "aura": 1}
TRACK = [
    ("soulstone", "WARLOCK", ["Soulstone Resurrection"], {"aura": 1, "level": 18}),
    ("spellstone", "WARLOCK", ["Spellstone", "Greater Spellstone", "Major Spellstone"],
     {**OWN_AURA, "level": 36, "label": "Piedra de hechizos (cualquiera)"}),
    ("voidsacrifice", "WARLOCK", ["Sacrifice"],
     {**OWN_AURA, "level": 16, "label": "Sacrificio (escudo del abisario)"}),
    ("demonsacrifice", "WARLOCK", [18789, 18790, 18791, 18792],
     {"own": 1, "spell": 18788, "label": "Sacrificio demoníaco"}),
    ("shadowtrance", "WARLOCK", ["Shadow Trance"], {**OWN_AURA, "level": 10}),
    ("feldomination", "WARLOCK", ["Fel Domination"], {"own": 1}),
    ("metamorphosis", "WARLOCK", ["Metamorphosis"], {"own": 1}),
    ("arcanepower", "MAGE", ["Arcane Power"], {"own": 1}),
    ("presenceofmind", "MAGE", ["Presence of Mind"], {"own": 1}),
    ("magecasting", "MAGE", [12536], {**OWN_AURA, "level": 10}),
    ("combustion", "MAGE", ["Combustion"], {"own": 1}),
    ("evocation", "MAGE", ["Evocation"], {"own": 1}),
    ("iceblock", "MAGE", ["Ice Block"], {"own": 1}),
    ("icyveins", "MAGE", ["Icy Veins"], {"own": 1}),
    ("powerinfusion", "PRIEST", ["Power Infusion"], {"level": 40}),
    ("painsuppression", "PRIEST", ["Pain Suppression"]),
    ("innerfocus", "PRIEST", ["Inner Focus"], {"own": 1}),
    ("spirittap", "PRIEST", [15271], {**OWN_AURA, "level": 10}),
    ("fade", "PRIEST", ["Fade"], {"own": 1}),
    ("innervate", "DRUID", ["Innervate"], {"level": 40}),
    ("druidswiftness", "DRUID", [17116], {"own": 1}),
    ("druidcasting", "DRUID", [16870], {**OWN_AURA, "level": 10}),
    ("tigersfury", "DRUID", ["Tiger's Fury"], {"own": 1}),
    ("dash", "DRUID", ["Dash"], {"own": 1}),
    ("frenziedregen", "DRUID", ["Frenzied Regeneration"], {"own": 1}),
    ("freedom", "PALADIN", ["Blessing of Freedom"]),
    ("protection", "PALADIN", ["Blessing of Protection"]),
    ("sacrifice", "PALADIN", ["Blessing of Sacrifice"]),
    ("divineshield", "PALADIN", ["Divine Shield", "Divine Protection"],
     {"own": 1, "label": "Escudo o protección divina"}),
    ("divinefavor", "PALADIN", ["Divine Favor"], {"own": 1}),
    ("holyshield", "PALADIN", ["Holy Shield"], {"own": 1}),
    ("avengingwrath", "PALADIN", ["Avenging Wrath"], {"own": 1}),
    ("shamanswiftness", "SHAMAN", [16188], {"own": 1}),
    ("shamancasting", "SHAMAN", [16246], {**OWN_AURA, "level": 10}),
    ("shamanflurry", "SHAMAN", [16257], {**OWN_AURA, "level": 10}),
    ("quickshots", "HUNTER", ["Quick Shots"], {**OWN_AURA, "level": 10}),
    ("deterrence", "HUNTER", ["Deterrence"], {"own": 1}),
    ("feigndeath", "HUNTER", ["Feign Death"], {"own": 1}),
    ("bladeflurry", "ROGUE", ["Blade Flurry"], {"own": 1}),
    ("adrenalinerush", "ROGUE", ["Adrenaline Rush"], {"own": 1}),
    ("sprint", "ROGUE", ["Sprint"], {"own": 1}),
    ("stealth", "ROGUE", ["Stealth"], {"own": 1}),
    ("vanish", "ROGUE", ["Vanish"], {**OWN_AURA, "level": 22}),
    ("coldblood", "ROGUE", ["Cold Blood"], {"own": 1}),
    ("recklessness", "WARRIOR", ["Recklessness"], {"own": 1}),
    ("deathwish", "WARRIOR", ["Death Wish"], {"own": 1}),
    ("retaliation", "WARRIOR", ["Retaliation"], {"own": 1}),
    ("shieldblock", "WARRIOR", ["Shield Block"], {"own": 1}),
    ("laststand", "WARRIOR", ["Last Stand"], {"own": 1}),
    ("sweepingstrikes", "WARRIOR", ["Sweeping Strikes"], {"own": 1}),
    ("bloodrage", "WARRIOR", ["Bloodrage"], {**OWN_AURA, "level": 10}),
    ("warriorenrage", "WARRIOR", [12880], {**OWN_AURA, "level": 10}),
    ("warriorflurry", "WARRIOR", [12966], {**OWN_AURA, "level": 10}),
]


def table(name, build, folder):
    path = folder / f"{name}.csv"
    url = f"https://wago.tools/db2/{name}/csv?build={build}"
    request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
    with urllib.request.urlopen(request, timeout=120) as response:
        path.write_bytes(response.read())
    with open(path, encoding="utf-8", newline="") as handle:
        return list(csv.DictReader(handle))


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"\d+(\.\d+){3}", sys.argv[1]):
        sys.exit("usage: scripts/bufftools-data.py <build, e.g. 1.60.1.71619>")
    build = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        tables = {name: table(name, build, pathlib.Path(tmp))
                  for name in ("SpellName", "SkillLineAbility", "SpellLevels", "SpellEffect")}

    has_aura = {int(r["SpellID"]) for r in tables["SpellEffect"] if int(r["EffectAura"])}
    by_name = collections.defaultdict(list)
    for r in tables["SpellName"]:
        if int(r["ID"]) in has_aura:
            by_name[r["Name_lang"]].append(int(r["ID"]))
    level = {int(r["SpellID"]): int(r["SpellLevel"]) for r in tables["SpellLevels"]}
    masks = collections.defaultdict(set)
    for r in tables["SkillLineAbility"]:
        masks[int(r["Spell"])].add(int(r["ClassMask"]))

    seen = {}
    lines = [
        "-- BuffTools data: which spells belong to each category. GENERATED by",
        f"-- scripts/bufftools-data.py from the tables of build {build}: do not edit by hand.",
        "--",
        "-- key: name used in the saved options. class/level: who can cast it and from which level.",
        "-- icon: spell whose icon and name stand for the entry. ids: every rank and equivalent.",
        "-- track: only for the player's own strip; elsewhere they count as everything else.",
        "",
        "local _, ns = ...",
        "",
        "ns.Data = {",
    ]
    for category, entries in (("heals", HEALS), ("group", GROUP), ("own", OWN), ("track", TRACK)):
        lines.append(f"  {category} = {{")
        for key, cls, names, *rest in entries:
            options = rest[0] if rest else {}
            ids, learned = [], []
            for name in names:
                found = by_name[name] if isinstance(name, str) else [name] if name in has_aura else []
                if not found:
                    sys.exit(f"{key}: no aura called {name!r} in build {build}")
                ids += found
                learned += [i for i in found if cls and CLASS_MASK[cls] in masks[i]]
            for i in ids:
                if i in seen:
                    sys.exit(f"spell {i} is both in {seen[i]} and {key}")
                seen[i] = key
            levels = [level[i] for i in learned if level.get(i)]
            minimum = options.get("level") or (min(levels) if levels else 1)
            fields = [f'key = "{key}"']
            if cls:
                fields.append(f'class = "{cls}"')
            fields.append(f"level = {minimum}")
            fields.append(f"icon = {options.get("spell") or (learned or ids)[0]}")
            if options.get("label"):
                fields.append(f'label = "{options["label"]}"')
            fields += [f"{flag} = true" for flag in ("party", "aura", "blessing", "own") if options.get(flag)]
            if options.get("spell"):
                fields.append(f"spell = {options['spell']}")
            lines.append(f"    {{ {', '.join(fields)},")
            row = "      ids = {"
            for i in sorted(ids):
                piece = f" {i},"
                if len(row) + len(piece) > 96:
                    lines.append(row)
                    row = "       "
                row += piece
            lines.append(row + " } },")
        lines.append("  },")
    lines.append("}")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{OUT.relative_to(ROOT)}: {len(seen)} spells")


if __name__ == "__main__":
    main()
