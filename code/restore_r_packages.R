# Install the R package versions of renv.lock in the folder r-library/.
# Run once, in the project folder:  Rscript --vanilla code/restore_r_packages.R
# ABTRISE_config.R uses r-library/ when it exists. Your own R library is not changed.

if (!file.exists("renv.lock")) stop("Run this in the project folder, where renv.lock is.")

dir.create("r-library", showWarnings = FALSE)
.libPaths("r-library")
install.packages("renv", repos = "https://cloud.r-project.org")
renv::restore(project = getwd(), library = "r-library", lockfile = "renv.lock", prompt = FALSE)
