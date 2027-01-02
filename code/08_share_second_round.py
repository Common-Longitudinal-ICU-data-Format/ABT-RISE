import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 08, only after ABTRISE_second_round.R: the folder that leaves the site for the second round (D-97).
    # The same rules for small counts as in step 07: helper/disclosure.py.
    from helper import disclosure
    from helper.params import ROOT, load_site_config

    _share = ROOT / "output_to_share_second_round"
    _report = disclosure.build_share(ROOT / "output_phi" / "second_round", _share, load_site_config()["site_name"])
    print(f"Numbers hidden: {sum(_report['hidden'].values())}")
    print(f"Folder to share: {_share}. Look through it before you send it.")
    return


if __name__ == "__main__":
    app.run()
