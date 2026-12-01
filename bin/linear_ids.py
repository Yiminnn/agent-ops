"""The one Python parse of LINEAR_TEAM, for commitments-render.py and the embedded Python of drift-check.sh and drift-audit.sh.
The shell twin is id_re in session-lib.sh.

LINEAR_TEAM holds one or more Linear team keys, separated by spaces, in priority order ("ENG DEF"); unset or empty means
"DEF", the behaviour before the config named keys. An issue id is valid when it is <one of the keys>-<digits>.
"""
import re


def team_keys(value):
    keys = (value or "DEF").split()
    bad = [k for k in keys if not re.fullmatch(r"[A-Z][A-Z0-9]*", k)]
    if bad: raise ValueError(f'LINEAR_TEAM holds {bad[0]!r}: want team keys separated by spaces, such as LINEAR_TEAM="ENG DEF"')
    return keys


def id_re(keys):  # an issue id of a configured team, for re.fullmatch
    return "(?:" + "|".join(keys) + r")-\d+"


def refs(text, keys):  # the ids a line names, in either form ("ENG-5" or "ENG 5", as PR bodies write it), as KEY-n
    return {f"{k}-{n}" for k, n in re.findall(r"\b(" + "|".join(keys) + r")[- ](\d+)\b", text)}


def mention(issue):  # one id as a PR title, body or branch names it: ENG 5, ENG-5, eng_5, eng5 in any case; not ENG-50, not BENG-5. _ is a separator, not a word letter
    k, n = issue.split("-")
    return re.compile(rf"(?i)(?<![a-z0-9]){re.escape(k)}[-_ ]?{n}(?![0-9])")


def named(keys):  # "ENG-n or DEF-n", for messages
    return " or ".join(k + "-n" for k in keys)
