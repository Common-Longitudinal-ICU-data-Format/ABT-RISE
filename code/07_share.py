import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 07: the folder that leaves the site, output/final_no_phi/, from the full results in output/intermediate_phi/results/.
    # It hides counts of 1 to 10, and a second count where a total would give a hidden one back (D-93).
    # It runs last, and only after every script finished. The rules and the list of shared files: helper/disclosure.py.
    from helper import disclosure
    from helper.params import RESULTS, SHARE, load_site_config

    report = disclosure.build_share(RESULTS, SHARE, load_site_config()["site_name"])
    return SHARE, report


@app.cell
def _(SHARE, report):
    for _name, _n in report["hidden"].items():
        print(f"  {_n:>5} numbers hidden in {_name}")
    print(f"Stay at the site, in output/intermediate_phi/results/: {len(report['stayed'])} files (pictures, text tables, details of this site)")
    print(f"Folder to share: {SHARE}. Look through it before you send it.")
    return


if __name__ == "__main__":
    app.run()
