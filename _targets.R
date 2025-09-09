# Created by use_targets().
# Follow the comments below to fill in this target script.
# Then follow the manual to check and run the pipeline:
#   https://books.ropensci.org/targets/walkthrough.html#inspect-the-pipeline

# Load packages required to define the pipeline:
pacman::p_load(targets, tarchetypes, tidyverse, here, quarto)
# library(tarchetypes) # Load other packages as needed.

# Set target options:
tar_option_set(
  packages = c(
    "tidyverse",
    "here",
    "janitor",
    "readxl",
    "arrow",
    "fixest",
    "did",
    "sf"
  ) # Packages that your targets need for their tasks.
  # format = "qs", # Optionally set the default storage format. qs is fast.
  #
  # Pipelines that take a long time to run may benefit from
  # optional distributed computing. To use this capability
  # in tar_make(), supply a {crew} controller
  # as discussed at https://books.ropensci.org/targets/crew.html.
  # Choose a controller that suits your needs. For example, the following
  # sets a controller that scales up to a maximum of two workers
  # which run as local R processes. Each worker launches when there is work
  # to do and exits if 60 seconds pass with no tasks to run.
  #
  #   controller = crew::crew_controller_local(workers = 2, seconds_idle = 60)
  #
  # Alternatively, if you want workers to run on a high-performance computing
  # cluster, select a controller from the {crew.cluster} package.
  # For the cloud, see plugin packages like {crew.aws.batch}.
  # The following example is a controller for Sun Grid Engine (SGE).
  # 
  #   controller = crew.cluster::crew_controller_sge(
  #     # Number of workers that the pipeline can scale up to:
  #     workers = 10,
  #     # It is recommended to set an idle time so workers can shut themselves
  #     # down if they are not running tasks.
  #     seconds_idle = 120,
  #     # Many clusters install R as an environment module, and you can load it
  #     # with the script_lines argument. To select a specific verison of R,
  #     # you may need to include a version string, e.g. "module load R/4.3.2".
  #     # Check with your system administrator if you are unsure.
  #     script_lines = "module load R"
  #   )
  #
  # Set other options as needed.
)

# Run the R scripts in the R/ folder with your custom functions:
tar_source()
# tar_source("other_functions.R") # Source other scripts as needed.

# Debug using browser() and
# targets::tar_make(callr_function = NULL, use_crew = F, as_job = F)

# Replace the target list below with your own:
list(
  tar_target(
    name = polos_path,
    command = here::here("data/raw/polos.xlsx"),
    format = "file"
  ),
  tar_target(
    name = mun_dict_path,
    command = here::here("data/catalogues/municipios.xlsx"),
    format = "file"
  ),
  tar_target(
    name = municipios_path,
    command = here::here("data/shapes/MG_2020_Integrado/conjunto_de_datos/"),
    format = "file"
  ),
  tar_target(
    name = municipios,
    command = open_municipios(municipios_path)
  ),
  tar_target(
    name = polos,
    command = clean_polos(polos_path, mun_dict_path) 
  ),
  tar_target(
    name = employment_monthly_raw,
    command = fetch_employment_monthly(),
    # age = as.difftime(30, units = "days"),
    format = "feather"
  ),
  tar_target(
    name = employment_monthly,
    command = clean_employment_monthly(employment_monthly_raw, polos),
    format = "feather"
  ),
  tar_target(
    name = balanced_panel,
    command = make_balanced_panel(employment_monthly),
    format = "feather",
    memory = "transient",
    garbage_collection = TRUE
  ),
  tar_target(
    name = did_data,
    command = prepare_did_data(balanced_panel)
  ),
  tar_target(
    name = sunab_results,
    command = estimate_sunab(did_data),
    garbage_collection = TRUE
  ),
  tar_target(
    name = sunab_long_term_results,
    command = estimate_sunab_long_term(did_data),
    garbage_collection = TRUE
  ),
  tar_target(
    name = write_data,
    command = {
      did_data |>
        readr::write_csv(here::here("data/clean/did_data.csv"))
    }
  ),
  tar_quarto(
    name = data_report,
    path = here::here("notebooks/review_data.qmd")
  )

)
