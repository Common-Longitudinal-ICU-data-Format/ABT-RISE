"""The folder that leaves the site: small counts are hidden, and no shown number gives one back. Made-up numbers only."""
import csv
import json

import pytest

from helper import consort, disclosure
from helper.disclosure import Rule


def rows(header: str, *lines: str) -> list[dict]:
    names = header.split(",")
    return [dict(zip(names, line.split(","), strict=True)) for line in lines]


def column(table: list[dict], name: str) -> list[str]:
    return [row[name] for row in table]


# ---- one table ----------------------------------------------------------------------------------
def test_counts_of_1_to_10_are_hidden_and_zero_is_shown():
    table = disclosure.protect(rows("reason,n_days", "a,0", "b,1", "c,10", "d,11", "e,NA"), Rule())
    assert column(table, "n_days") == ["0", "", "", "11", "NA"]      # NA: never known. Empty: hidden


def test_a_hidden_count_takes_the_numbers_made_from_it_along():
    table = disclosure.protect(rows("vent_day,n,pct_died,median_vfd,sd", "1,200,12.5,20,3.1", "2,7,14.3,21,2.2"), Rule())
    assert table[0] == {"vent_day": "1", "n": "200", "pct_died": "12.5", "median_vfd": "20", "sd": "3.1"}
    assert table[1] == {"vent_day": "2", "n": "", "pct_died": "", "median_vfd": "", "sd": ""}


def test_numbers_of_hospitals_and_copies_are_not_counts_of_patients():
    table = disclosure.protect(rows("term,estimate,n,n_hospitals,n_copies", "SAT,1.25,900,4,2"), Rule())
    assert table == rows("term,estimate,n,n_hospitals,n_copies", "SAT,1.25,900,4,2")


def test_a_part_is_hidden_when_the_rest_is_small():
    # 300 eligible days, 295 with a trial: 5 days without one can be worked out
    table = disclosure.protect(rows("h,n_eligible,n_delivered,raw_rate", "A,300,295,0.983", "B,300,200,0.667"),
                               Rule(parts=[("n_delivered", "n_eligible")]))
    assert column(table, "n_eligible") == ["300", "300"]
    assert column(table, "n_delivered") == ["", "200"] and column(table, "raw_rate") == ["", "0.667"]


def test_a_hidden_cell_cannot_be_subtracted_from_its_total():
    table = disclosure.protect(rows("TP,TN,FP,FN,n_pairs", "60,400,25,5,490"), Rule(sums=[("TP", "TN", "FP", "FN", "n_pairs")]))
    assert table == rows("TP,TN,FP,FN,n_pairs", "60,400,,,490")      # the next smallest cell goes too, not the total


def test_a_hidden_hospital_cannot_be_subtracted_from_the_site():
    table = disclosure.protect(rows("trial,hospital_id,n", "SAT,A,500", "SAT,B,4", "SAT,C,80", "SBT,A,90", "SBT,B,70"),
                               Rule(over=(("trial",), ("n",))))
    assert column(table, "n") == ["500", "", "", "90", "70"]


def test_rows_and_columns_are_protected_together():
    # Hiding B's second cell leaves one hidden cell in a column, which then needs a partner as well
    table = disclosure.protect(rows("h,TP,FN,n_pairs", "A,50,60,110", "B,20,5,25", "C,30,40,70"),
                               Rule(sums=[("TP", "FN", "n_pairs")], over=((), ("TP", "FN", "n_pairs"))))
    for name in ("TP", "FN", "n_pairs"):
        assert column(table, name).count("") != 1
    for row in table:
        assert [row["TP"], row["FN"], row["n_pairs"]].count("") != 1


def test_a_share_that_gives_a_small_count_back_is_hidden():
    table = disclosure.protect(rows("day,n_days,rate", "1,200,50.0", "2,200,2.5", "3,200,98.0"), Rule(shares=[("rate", "n_days")]))
    assert column(table, "rate") == ["50.0", "", ""]


def test_a_dropped_column_is_gone():
    assert disclosure.protect(rows("element,median,max", "age,63,104"), Rule(drop=("max",))) == [{"element": "age", "median": "63"}]


RANGES = "group,from,to,n,most_from,most_to,outside"


# ---- ranges -------------------------------------------------------------------------------------
def test_neighbouring_ranges_are_merged_until_each_has_11_patients():
    table = rows("group,from,to,n", "a,0,0,40", "a,1,1,3", "a,2,2,4", "a,3,3,0", "a,4,4,9", "a,5,,2")
    merged = disclosure.protect(table, Rule(ranges=("group",)))
    assert merged == rows(RANGES, "a,0,0,40,0,0,0", "a,1,,18,1,,0")      # the last ones join the range before them
    assert sum(int(row["n"]) for row in merged) == sum(int(row["n"]) for row in table)


def test_a_group_of_fewer_than_11_patients_has_one_row_without_a_count():
    merged = disclosure.protect(rows("group,from,to,n", "a,0,0,4", "a,1,,5", "b,0,0,0", "b,1,,30"), Rule(ranges=("group",)))
    assert merged == rows(RANGES, "a,0,,,0,,0", "b,0,,30,1,,0")


def test_a_large_range_is_not_lost_among_its_small_neighbours():
    # A drug that almost nobody gets: 500 patients at 0 and 4 above. "504 patients from 0 to 1" alone would give a median of 0.5
    table = rows("group,from,to,n", "a,0,0.001,500", "a,0.001,0.5,3", "a,0.5,1,1")
    assert disclosure.protect(table, Rule(ranges=("group",))) == rows(RANGES, "a,0,1,504,0,0.001,10")     # at most 10 lie outside 0 to 0.001
    # Small ranges on both sides: 7 before and 6 after, so at most 20 outside. No exact count of them is shown
    table = rows("group,from,to,n", "a,0,0,7", "a,1,1,300", "a,2,2,6")
    assert disclosure.protect(table, Rule(ranges=("group",))) == rows(RANGES, "a,0,2,313,1,1,20")


# ---- the flow diagram ---------------------------------------------------------------------------
def flow(excluded: int) -> dict:
    nodes = [consort.box("all", consort.line("all", "All", 1000)),
             consort.exclusion("first", excluded, [consort.line("a", "Reason A", excluded - 2), consort.line("b", "Reason B", 2)]),
             consort.box("left", consort.line("left", "Left", 1000 - excluded)),
             consort.exclusion("second", 300, [consort.line("c", "Reason C", 300)]),
             consort.box("end", consort.line("end", "End", 700 - excluded))]
    return consort.diagram("cohort", "Cohort", "X", nodes, {}, "v")


def test_no_step_of_the_flow_diagram_gives_a_hidden_number_back():
    doc = disclosure.protect_diagram(flow(7))
    n = {(node["id"], line["id"]): line["n"] for node in doc["nodes"] for line in node["lines"]}
    assert n[("first", "total")] is None and n[("first", "a")] is None and n[("first", "b")] is None
    assert n[("left", "left")] is None                               # 1000 - Left would be the excluded
    assert n[("all", "all")] == 1000 and n[("end", "end")] == 693
    assert n[("second", "total")] is None                            # Left = End + second exclusion
    consort.check(doc)                                               # a hidden step is not an error


def test_a_denominator_does_not_show_a_hidden_step():
    nodes = [*flow(7)["nodes"], consort.panel("more", "Of these", consort.line("x", "X", 400, 993))]
    doc = disclosure.protect_diagram(consort.diagram("cohort", "Cohort", "X", nodes, {}, "v"))
    assert doc["nodes"][-1]["lines"][0] == {"id": "x", "label": "X", "n": 400, "denominator": None}


def test_a_diagram_with_large_steps_stays_as_it_is():
    nodes = flow(7)["nodes"]
    large = [nodes[0], consort.exclusion("first", 300, [consort.line("a", "A", 200), consort.line("b", "B", 100)]),
             consort.box("left", consort.line("left", "Left", 700))]
    doc = consort.diagram("cohort", "Cohort", "X", large, {}, "v")
    assert disclosure.protect_diagram(doc) == doc


def test_hidden_steps_stay_unknown_when_sites_are_added_up(tmp_path):
    other = flow(100)
    other["sites"] = ["Y"]
    pooled = consort.pool([disclosure.protect_diagram(flow(7)), other])
    n = {node["id"]: node["lines"][0]["n"] for node in pooled["nodes"]}
    assert n["first"] is None and n["all"] == 2000 and n["end"] == 693 + 600
    consort.save(pooled, tmp_path)                                   # it can be drawn


# ---- the rules of single files: found by trying to work hidden counts of a made-up run out --------
@pytest.mark.parametrize("name, table, hidden", [
    ("diagnostics/SAT_awakening_summary.csv", rows("sat_definition,hospital_id,n_interruptions,n_awake_4h,n_extubated_first,n_not_awake", "p,A,300,200,6,94"),
     {"n_extubated_first", "n_not_awake"}),
    ("diagnostics/missingness_analysis_level_summary.csv", rows("analysis,n_total,n_complete,n_excluded", "A3,900,895,5"), {"n_complete", "n_excluded"}),
    ("A6_expected_by_hospital.csv", rows("trial,hospital_id,n_eligible_days,n_delivered,n_patients,deff_cluster,expected_rate", "SAT,A,300,4,150,2.0,0.31"),
     {"n_delivered", "deff_cluster", "expected_rate"}),
    ("A6_expected_by_hospital.csv", rows("trial,hospital_id,n_eligible_days,n_delivered,n_patients,deff_cluster,expected_rate", "SAT,A,30,15,5,6.0,0.31"),
     {"n_patients", "deff_cluster", "expected_rate"}),
])
def test_a_hidden_count_of_this_file_cannot_be_worked_out(name, table, hidden):
    (row,) = disclosure.protect(table, disclosure.rule_for(name))
    assert {column for column, text in row.items() if text == ""} == hidden


def test_discordant_cell_counts_hides_small_cells_and_complements():
    rule = disclosure.rule_for("A3_tte_outcomes/models/A3_discordant_cell_counts.csv")
    assert rule is not None
    assert disclosure.rule_for("A3_tte_outcomes/models/A3_discordant_validity_coefs.csv") is not None
    table = rows(
        "trial,gate,discordant_group,n_days,n_events,n_hospitalizations",
        "SAT,primary,neither,200,40,120",
        "SAT,primary,sig_only,8,2,6",
        "SAT,primary,fs_only,50,15,35",
        "SAT,primary,both,100,95,80",
    )
    protected = disclosure.protect(table, rule)
    assert column(protected, "n_days") == ["200", "", "", "100"]              # sig_only small (8) + fs_only partner (50)
    assert column(protected, "n_events") == ["40", "", "15", ""]             # sig_only small (2) + both (100 - 95 = 5)
    assert column(protected, "n_hospitalizations") == ["120", "", "", "80"]  # sig_only small (6) + fs_only partner (35)


def test_round2_n_patients_complementary_suppression_across_hospitals():
    table = rows(
        "trial,hospital_id,n_eligible_days,n_delivered,n_patients,deff_cluster,expected_rate",
        "SAT,A,200,80,100,2.0,0.40",
        "SAT,B,25,12,8,3.1,0.45",
        "SAT,C,80,30,40,2.0,0.38",
    )
    protected = disclosure.protect(table, disclosure.rule_for("A6_expected_by_hospital.csv"))
    assert column(protected, "n_patients") == ["100", "", ""]
    assert column(protected, "deff_cluster") == ["2.5", "", ""]
    assert column(protected, "expected_rate") == ["0.40", "", ""]


def test_discordant_counts_hide_small_non_event_hospitalizations_and_repeat_days():
    table = rows(
        "trial,gate,discordant_group,n_days,n_events,n_hospitalizations",
        "SAT,primary,neither,25,11,12",
        "SAT,primary,sig_only,60,15,30",
        "SAT,primary,fs_only,30,12,29",
        "SAT,primary,both,100,30,60",
    )
    protected = disclosure.protect(table, disclosure.rule_for("A3_tte_outcomes/models/A3_discordant_cell_counts.csv"))
    # neither has n_hospitalizations - n_events = 1 (small) -> hide n_events + partner (fs_only=12)
    assert column(protected, "n_events") == ["", "15", "", "30"]
    # fs_only has n_days - n_hospitalizations = 1 (small) -> hide n_hospitalizations + partner (neither=12)
    assert column(protected, "n_hospitalizations") == ["", "30", "", "60"]


def test_discordant_counts_protect_nested_primary_and_10pct_gates():
    # Case 1: 10pct adds only 1 event total across the extra hospital-years -> all 10pct n_events hidden, primary intact.
    small_total = rows(
        "trial,gate,discordant_group,n_days,n_events,n_hospitalizations",
        "SAT,primary,neither,100,29,60",
        "SAT,primary,sig_only,100,40,65",
        "SAT,primary,fs_only,100,50,75",
        "SAT,primary,both,100,60,80",
        "SAT,10pct,neither,120,30,75",
        "SAT,10pct,sig_only,100,40,65",
        "SAT,10pct,fs_only,100,50,75",
        "SAT,10pct,both,100,60,80",
    )
    rule = disclosure.rule_for("A3_tte_outcomes/models/A3_discordant_cell_counts.csv")
    p1 = disclosure.protect(small_total, rule)
    assert column(p1[:4], "n_events") == ["29", "40", "50", "60"]
    assert column(p1[4:], "n_events") == ["", "", "", ""]

    # Case 2: 10pct adds 26 events total, with diff = [1, 25, 0, 0] -> hide both differing 10pct cells, primary intact.
    partial_diff = rows(
        "trial,gate,discordant_group,n_days,n_events,n_hospitalizations",
        "SAT,primary,neither,100,29,60",
        "SAT,primary,sig_only,100,40,65",
        "SAT,primary,fs_only,100,50,75",
        "SAT,primary,both,100,60,80",
        "SAT,10pct,neither,120,30,75",
        "SAT,10pct,sig_only,140,65,95",
        "SAT,10pct,fs_only,100,50,75",
        "SAT,10pct,both,100,60,80",
    )
    p2 = disclosure.protect(partial_diff, rule)
    assert column(p2[:4], "n_events") == ["29", "40", "50", "60"]
    assert column(p2[4:], "n_events") == ["", "", "50", "60"]

    # Case 3: primary hides n_events (12 - 11 = 1), 10pct has identical n_events=11 with larger n_hospitalizations=35 ->
    # 10pct must not restore the hidden primary count.
    mirror = rows(
        "trial,gate,discordant_group,n_days,n_events,n_hospitalizations",
        "SAT,primary,neither,30,11,12",
        "SAT,primary,sig_only,100,40,65",
        "SAT,primary,fs_only,100,50,75",
        "SAT,primary,both,100,60,80",
        "SAT,10pct,neither,60,11,35",
        "SAT,10pct,sig_only,130,60,90",
        "SAT,10pct,fs_only,130,70,100",
        "SAT,10pct,both,130,80,110",
    )
    p3 = disclosure.protect(mirror, rule)
    assert p3[0]["n_events"] == ""
    assert p3[4]["n_events"] == ""


def test_round2_hides_n_patients_and_deff_when_few_repeated_day_patients():
    table = rows(
        "trial,hospital_id,n_eligible_days,n_delivered,n_patients,deff_cluster,expected_rate",
        "SAT,A,12,12,11,1.17,0.40",
        "SAT,B,80,30,40,2.00,0.38",
        "SAT,C,200,80,100,2.00,0.42",
    )
    protected = disclosure.protect(table, disclosure.rule_for("A6_expected_by_hospital.csv"))
    # A has n_eligible_days - n_patients = 1 -> hide A's n_patients (and B as complementary partner) and blank deff_cluster.
    assert column(protected, "n_patients") == ["", "", "100"]
    assert column(protected, "deff_cluster") == ["", "", "2.5"]


def test_round2_coarsens_and_bounds_deff_cluster_against_small_cluster_recovery():
    table = rows(
        "trial,hospital_id,n_eligible_days,n_delivered,n_patients,deff_cluster,expected_rate",
        "SAT,SolCase,100,40,50,2.02,0.40",    # exact 2.02 would imply one 1-day and one 3-day patient -> coarsened to bin midpoint 2.5
        "SAT,Uniform,100,40,50,2.00,0.40",    # maps to the exact same coarsened bin 2.5 as SolCase
        "SAT,TooSmall,80,30,40,2.10,0.38",    # n_eligible_days < 100 and n_patients < 44 -> blanked
        "SAT,Outlier,100,40,50,5.00,0.40",    # above d_safe_max (3.14) -> blanked
        "SAT,SingleDay,100,40,100,1.00,0.40", # n_eligible_days == n_patients -> exact 1.0
    )
    protected = disclosure.protect(table, disclosure.rule_for("A6_expected_by_hospital.csv"))
    assert column(protected, "deff_cluster") == ["2.5", "2.5", "", "", "1.0"]


def test_complete_release_hides_small_nested_gate_diff_across_cells_coefs_and_specs(results, tmp_path):
    write(results, "A3_tte_outcomes/models/X_A3_discordant_cell_counts.csv",
          "trial,gate,discordant_group,n_days,n_events,n_hospitalizations\n"
          "SAT,primary,neither,100,25,60\n"
          "SAT,primary,sig_only,100,30,60\n"
          "SAT,primary,fs_only,100,30,60\n"
          "SAT,primary,both,100,35,60\n"
          "SAT,10pct,neither,105,26,65\n"
          "SAT,10pct,sig_only,100,30,60\n"
          "SAT,10pct,fs_only,100,30,60\n"
          "SAT,10pct,both,100,35,60\n")
    write(results, "A3_tte_outcomes/models/X_A3_discordant_validity_coefs.csv",
          "trial,gate,term,estimate,n,model_role,model\n"
          "SAT,primary,SAT_sig_only,1.5,400,four_group,A3_discordant_SAT_primary_4grp\n"
          "SAT,10pct,SAT_sig_only,1.5,405,four_group,A3_discordant_SAT_10pct_4grp\n")
    write(results, "diagnostics/X_model_specs_a345.csv",
          "model,n_rows,n_rows_certain,n_hospitalizations,n_events\n"
          "A3_discordant_SAT_primary_4grp,400,0,200,120\n"
          "A3_discordant_SAT_10pct_4grp,405,0,205,121\n")
    share = tmp_path / "share_nested"
    disclosure.build_share(results, share, "X")
    with open(share / "A3_tte_outcomes/models/X_A3_discordant_cell_counts.csv", encoding="utf-8", newline="") as f:
        cells = list(csv.DictReader(f))
    with open(share / "A3_tte_outcomes/models/X_A3_discordant_validity_coefs.csv", encoding="utf-8", newline="") as f:
        coefs = list(csv.DictReader(f))
    with open(share / "diagnostics/X_model_specs_a345.csv", encoding="utf-8", newline="") as f:
        specs = list(csv.DictReader(f))
    assert column(cells[4:], "n_events") == ["", "", "", ""]
    assert column(cells[4:], "n_days") == ["", "", "", ""]
    assert column(coefs, "n") == ["400", ""]
    assert specs[0]["n_events"] == "120" and specs[1]["n_events"] == ""
    assert specs[0]["n_rows"] == "400" and specs[1]["n_rows"] == ""
    assert specs[0]["n_hospitalizations"] == "200" and specs[1]["n_hospitalizations"] == ""


# ---- the whole folder ---------------------------------------------------------------------------
def write(folder, name: str, text: str) -> None:
    (folder / name).parent.mkdir(parents=True, exist_ok=True)
    (folder / name).write_text(text, encoding="utf-8")


@pytest.fixture
def results(tmp_path):
    folder = tmp_path / "results"
    write(folder, "diagnostics/X_delivery_counts_by_hospital.csv",
          "hospital_id,trial,definition,delivered_column,eligible_column,n_vent_days,n_eligible_days,n_delivered\n"
          "A,SAT,Main,d,e,900,500,200\nB,SAT,Main,d,e,300,100,6\nC,SAT,Main,d,e,400,150,70\n")
    write(folder, "diagnostics/X_table1_cohort_characteristics.csv", "Variable,Overall\nDied,3 (1.0%)\n")
    write(folder, "diagnostics/X_something_new.csv", "n\n3\n")
    write(folder, "diagnostics/X_fig_a.png", "picture")
    write(folder, "export_metadata_X.json", json.dumps({"definitions_version": "v9", "git_commit": "abc", "git_uncommitted_changes": False}))
    write(folder, "run_status.json", json.dumps({"ABTRISE_01_setup_c.R": "success"}))
    consort.save(flow(7), folder / "flow_diagrams")
    return folder


def test_the_shared_folder_holds_protected_tables_and_a_manifest(results, tmp_path):
    share = tmp_path / "share"
    write(share, "X_old_file.csv", "left from an earlier run\n")
    disclosure.build_share(results, share, "X")
    files = {str(path.relative_to(share)).replace("\\", "/") for path in share.rglob("*") if path.is_file()}
    assert files == {"diagnostics/X_delivery_counts_by_hospital.csv", "export_metadata_X.json", "flow_diagrams/consort_cohort_X.json",
                     "flow_diagrams/consort_cohort_X.png", "X_shared_files_manifest.csv"}
    with open(share / "X_shared_files_manifest.csv", encoding="utf-8", newline="") as handle:
        manifest = list(csv.DictReader(handle))
    assert {row["file"] for row in manifest} == files - {"X_shared_files_manifest.csv"}
    assert {(row["site"], row["definitions_version"], row["code_commit"], row["run_status"], row["uncommitted_changes"]) for row in manifest} == {
        ("X", "v9", "abc", "complete", "false")}
    assert "B,SAT,Main,d,e,300,100,\n" in (share / "diagnostics/X_delivery_counts_by_hospital.csv").read_text(encoding="utf-8")


def test_the_site_reads_what_was_hidden_and_what_stayed(results, tmp_path):
    report = disclosure.build_share(results, tmp_path / "share", "X")
    assert report["stayed"] == ["diagnostics/X_fig_a.png", "diagnostics/X_something_new.csv", "diagnostics/X_table1_cohort_characteristics.csv"]
    assert report["hidden"]["diagnostics/X_delivery_counts_by_hospital.csv"] == 2      # B, and C so that B cannot be worked out


@pytest.mark.parametrize("status", ['{"ABTRISE_01_setup_c.R": "error"}', None])
def test_a_run_that_did_not_finish_gives_nothing_to_share(results, tmp_path, status):
    if status is None:
        (results / "run_status.json").unlink()
    else:
        write(results, "run_status.json", status)
    share = tmp_path / "share"
    write(share, "X_old_file.csv", "left from an earlier run\n")
    with pytest.raises(ValueError, match="not complete"):
        disclosure.build_share(results, share, "X")
    assert not share.exists()


def test_a_column_with_an_identifier_stops_the_step_and_leaves_nothing(results, tmp_path):
    write(results, "diagnostics/X_delivery_rates_by_hospital.csv", "hospital_id,hospitalization_id,n_vent_days\nA,1,500\n")
    with pytest.raises(ValueError, match="hospitalization_id"):
        disclosure.build_share(results, tmp_path / "share", "X")
    assert not (tmp_path / "share").exists()


def test_a_new_run_starts_with_empty_folders_and_keeps_the_old_results(tmp_path):
    phi, share = tmp_path / "output/intermediate_phi", tmp_path / "output/final_no_phi"
    write(phi / "results", "X_old.csv", "n\n500\n")
    write(share, "X_old.csv", "n\n500\n")
    disclosure.start_run(phi, share)
    assert not share.exists() and not any(path.is_file() for path in (phi / "results").rglob("*"))
    assert (phi / "results" / "data_checks").is_dir() and (phi / "results" / "outcome_counts").is_dir()     # the steps write to them
    assert [path.name for path in (phi / "earlier_results").rglob("*.csv")] == ["X_old.csv"]
    disclosure.start_run(phi, share)                                 # nothing to keep: no second folder
    assert len(list((phi / "earlier_results").iterdir())) == 1
