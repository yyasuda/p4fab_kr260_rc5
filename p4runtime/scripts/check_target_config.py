#!/usr/bin/env python3
"""TargetConfigとP4Infoの基本的な構造・内容の整合を確認する（P4 programに依存する固定件数は持たない）。

確認内容:
  - JSONの重複key（TargetConfig、P4Infoとも。json.loadは重複keyを黙って後勝ちにするため明示的に拒否する）
  - TableListSize/RegisterListSize/CounterListSizeと、各Listの実件数の一致
  - 重複要素: Table名・Table ID、match field名・ID、action名・action ID、Register名、Counter名、
    GlobalActionsのID・名前、およびP4Info側のtable名、match field名・ID、actionRefs、register名、counter名
  - Table: 名前の集合がP4Infoと一致（P4Infoにtableがあれば、TableListが空でないこと）
      - match field: 名前、bit幅、match種別（VNP4 field_mask は P4Info OPTIONAL/field_mask と同等）
      - action: table内action名（P4Info action名の最終要素）の集合
      - DriverIndex: 全actionに必須で、0..n-1・重複なし（08-6-5a-2以降）。
        --allow-legacy-driverindexを指定した場合に限り、全actionに無いTargetConfig（patch 0018以前の旧形式）を
        WARNとして扱う。過去資料の調査専用であり、新規生成経路（generate_target_config.sh）では指定しない。
        一部のactionだけにある場合は、指定の有無によらず不整合。
      - DefaultActionIDがActionListのIDに含まれること
  - Register: 名前の集合、要素数（largest_index+1 == P4Info size）
  - Counter: 名前の集合、要素数（NumCounters == P4Info size）
終了コード: 0=整合、1=不整合、2=入力不正（読めない、JSONとして不正、重複key）。
"""
import argparse
import json
import sys
from collections import Counter


class DuplicateKeyError(ValueError):
    pass


def reject_duplicate_keys(pairs):
    seen = {}
    for k, v in pairs:
        if k in seen:
            raise DuplicateKeyError(f"duplicate JSON object key: {k!r}")
        seen[k] = v
    return seen


def load_json(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f, object_pairs_hook=reject_duplicate_keys)


def short(name):
    return name.rsplit(".", 1)[-1]


def as_list(x):
    if isinstance(x, dict):
        return list(x.values())
    return list(x or [])


def duplicates(values):
    return sorted(str(v) for v, n in Counter(values).items() if n > 1)


def p4info_match_kind(m):
    if "matchType" in m:
        return m["matchType"].lower()
    other = m.get("otherMatchType", "")
    return other.lower() if other else "unspecified"


def normalize_kind(kind):
    kind = kind.lower()
    return "optional" if kind in ("optional", "field_mask") else kind


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--target-config", required=True)
    ap.add_argument("--p4info", required=True)
    ap.add_argument("--allow-legacy-driverindex", action="store_true",
                    help="過去資料の調査専用: 全actionにDriverIndexが無い旧形式をWARNとする")
    args = ap.parse_args()
    try:
        tc = load_json(args.target_config)
        p4 = load_json(args.p4info)
    except (OSError, ValueError) as e:
        print(f"TARGETCONFIG_CHECK_INPUT_ERROR {e}")
        return 2
    if not isinstance(tc, dict) or not isinstance(p4, dict):
        print("TARGETCONFIG_CHECK_INPUT_ERROR top-level JSON value is not an object")
        return 2

    errors = []
    warnings = []

    def no_dups(what, values):
        d = duplicates(values)
        if d:
            errors.append(f"duplicate {what}: {d}")

    tables = as_list(tc.get("TableList"))
    regs = as_list(tc.get("RegisterList"))
    ctrs = as_list(tc.get("CounterList"))
    for key, lst in (("TableListSize", tables), ("RegisterListSize", regs), ("CounterListSize", ctrs)):
        if key not in tc:
            errors.append(f"{key} missing")
        elif tc[key] != len(lst):
            errors.append(f"{key}={tc[key]} but list has {len(lst)}")

    # 重複要素（TargetConfig）
    no_dups("TargetConfig table name", [t.get("Name") for t in tables])
    no_dups("TargetConfig table ID", [t.get("ID") for t in tables])
    no_dups("TargetConfig register name", [e.get("NameString") for e in regs])
    no_dups("TargetConfig counter name", [e.get("NameString") for e in ctrs])
    gacts = as_list(tc.get("GlobalActions"))
    no_dups("TargetConfig GlobalActions ID", [a.get("ID") for a in gacts])
    no_dups("TargetConfig GlobalActions name", [a.get("Name") for a in gacts])
    # 重複要素（P4Info）
    p4_table_list = p4.get("tables", [])
    no_dups("P4Info table name", [t["preamble"]["name"] for t in p4_table_list])
    no_dups("P4Info register name", [short(e["preamble"]["name"]) for e in p4.get("registers", [])])
    no_dups("P4Info counter name", [short(e["preamble"]["name"]) for e in p4.get("counters", [])])

    p4_tables = {t["preamble"]["name"]: t for t in p4_table_list}
    p4_actions = {a["preamble"]["id"]: a["preamble"]["name"] for a in p4.get("actions", [])}
    tc_tables = {t.get("Name"): t for t in tables}
    if set(tc_tables) != set(p4_tables):
        errors.append(f"table names differ: targetconfig={sorted(map(str, tc_tables))} p4info={sorted(p4_tables)}")
    for name in sorted(set(tc_tables) & set(p4_tables), key=str):
        t, pt = tc_tables[name], p4_tables[name]
        tmf_list = as_list(t.get("MatchFieldList"))
        pmf_list = pt.get("matchFields", [])
        no_dups(f"{name}: TargetConfig match field name", [m.get("Name") for m in tmf_list])
        no_dups(f"{name}: TargetConfig match field ID", [m.get("ID") for m in tmf_list])
        no_dups(f"{name}: P4Info match field name", [m.get("name") for m in pmf_list])
        no_dups(f"{name}: P4Info match field ID", [m.get("id") for m in pmf_list])
        if len(tmf_list) != len(pmf_list):
            errors.append(f"{name}: match field count {len(tmf_list)} vs {len(pmf_list)}")
        tmf = {m.get("Name"): m for m in tmf_list}
        pmf = {m["name"]: m for m in pmf_list}
        if set(tmf) != set(pmf):
            errors.append(f"{name}: match field names differ {sorted(map(str, tmf))} vs {sorted(pmf)}")
        for f in sorted(set(tmf) & set(pmf), key=str):
            if tmf[f].get("BitWidth") != pmf[f].get("bitwidth"):
                errors.append(f"{name}.{f}: bitwidth {tmf[f].get('BitWidth')} vs {pmf[f].get('bitwidth')}")
            if normalize_kind(str(tmf[f].get("MatchType", ""))) != normalize_kind(p4info_match_kind(pmf[f])):
                errors.append(f"{name}.{f}: match type {tmf[f].get('MatchType')} vs {p4info_match_kind(pmf[f])}")
        cfg = t.get("Config", {})
        acts = as_list(cfg.get("ActionList"))
        if cfg.get("ActionListSize") != len(acts):
            errors.append(f"{name}: ActionListSize={cfg.get('ActionListSize')} but list has {len(acts)}")
        no_dups(f"{name}: TargetConfig action name", [a.get("NameString") for a in acts])
        no_dups(f"{name}: TargetConfig action ID", [a.get("ID") for a in acts])
        refs = [r["id"] for r in pt.get("actionRefs", [])]
        no_dups(f"{name}: P4Info actionRefs ID", refs)
        if len(acts) != len(refs):
            errors.append(f"{name}: action count {len(acts)} vs P4Info actionRefs {len(refs)}")
        tc_act = {a.get("NameString") for a in acts}
        p4_act = {short(p4_actions.get(r, f"<unknown id {r}>")) for r in refs}
        if tc_act != p4_act:
            errors.append(f"{name}: actions differ {sorted(map(str, tc_act))} vs {sorted(p4_act)}")
        idx = [a.get("DriverIndex") for a in acts]
        have = [isinstance(i, int) and not isinstance(i, bool) for i in idx]
        if acts and not any(have):
            if args.allow_legacy_driverindex:
                warnings.append(f"{name}: ActionList has no DriverIndex (legacy TargetConfig format, allowed by --allow-legacy-driverindex)")
            else:
                errors.append(f"{name}: ActionList has no DriverIndex (required; legacy format is accepted only with --allow-legacy-driverindex)")
        elif not all(have):
            errors.append(f"{name}: DriverIndex present on only some actions")
        elif sorted(idx) != list(range(len(acts))):
            errors.append(f"{name}: DriverIndex not 0..{len(acts) - 1} without duplicates: {idx}")
        if t.get("DefaultActionID") not in {a.get("ID") for a in acts}:
            errors.append(f"{name}: DefaultActionID {t.get('DefaultActionID')} not in ActionList")

    def check_externs(kind, tc_list, p4_list, size_of):
        tcd = {e.get("NameString"): e for e in tc_list}
        p4d = {short(e["preamble"]["name"]): e for e in p4_list}
        if set(tcd) != set(p4d):
            errors.append(f"{kind} names differ: {sorted(map(str, tcd))} vs {sorted(p4d)}")
        for n in sorted(set(tcd) & set(p4d), key=str):
            try:
                p4_size = int(p4d[n].get("size"))  # P4Info JSON: int64 counter size is a string
            except (TypeError, ValueError):
                p4_size = None
            if size_of(tcd[n]) != p4_size:
                errors.append(f"{kind} {n}: size {size_of(tcd[n])} vs {p4d[n].get('size')}")

    check_externs("register", regs, p4.get("registers", []),
                  lambda e: e.get("Config", {}).get("largest_index", -2) + 1)
    check_externs("counter", ctrs, p4.get("counters", []),
                  lambda e: e.get("Config", {}).get("NumCounters"))

    summary = f"tables={len(tables)} registers={len(regs)} counters={len(ctrs)}"
    for w in warnings:
        print("TARGETCONFIG_P4INFO_WARN", w)
    if errors:
        for e in errors:
            print("TARGETCONFIG_P4INFO_MISMATCH", e)
        print("TARGETCONFIG_P4INFO_CHECK_FAIL", summary)
        return 1
    print("TARGETCONFIG_P4INFO_CHECK_PASS", summary)
    return 0


if __name__ == "__main__":
    sys.exit(main())
