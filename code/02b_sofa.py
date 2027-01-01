import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 02b: the worst SOFA of each ICU day, and of the first hours after intubation (P35, P36, 2.19).
    # SOFA is the step that needs the most memory. On its own it starts without the tables of the other
    # steps, and it can be run again alone. Its idea and its name come from the branch JHU_Hot_Fix.
    # If memory runs out, set sofa_batch_size in clif_config.json to a lower number.
    import polars as pl

    from helper import sofa, versions
    from helper.params import ROOT, load_params, load_site_config

    P, cfg = load_params(), load_site_config()
    PHI = ROOT / "output_phi"
    return P, PHI, cfg, pl, sofa, versions


@app.cell
def _(P, PHI, cfg, pl, sofa, versions):
    versions.require_current(P, PHI / "cohort.parquet")
    sofa.discard(PHI)  # so a run that stops halfway leaves no old scores
    _settings = str(PHI / "clif_cohort"), cfg["timezone"], cfg.get("sofa_batch_size", sofa.BATCH_SIZE)
    _days = sofa.worst_sofa(sofa.day_windows(pl.read_parquet(PHI / "cohort_days.parquet"), cfg["timezone"]), sofa.DAY, *_settings)
    versions.write(_days, PHI / sofa.DAYS_FILE, P)
    _first = sofa.worst_sofa(sofa.first_windows(pl.read_parquet(PHI / "cohort.parquet"), P), sofa.ID, *_settings)
    versions.write(_first, PHI / sofa.FIRST_FILE, P)
    print(f"SOFA: {_days.height:,} ICU days and {_first.height:,} hospitalizations")
    return


if __name__ == "__main__":
    app.run()
