
clean_polos <- function(polos_path, mun_dict_path) {
polos_raw <- polos_path |>
  read_excel() |>
  clean_names()

mun_dict <- mun_dict_path |>
  read_excel() |>
  clean_names() |>
  select(
    clave_mun_imss,
    id_municipio_inegi
  ) |>
  distinct() |>
  drop_na()

polos_clean <- polos_raw |>
  left_join(
    mun_dict,
    by = c("cve_municipio" = "clave_mun_imss")
  ) |>
  mutate(
    treat_start = as_date(publicacion),
    id_municipio_inegi = case_when(
      municipio == "IZTACALCO" ~ "09006",
      municipio == "IZTAPALAPA" ~ "09007",
      municipio == "GUSTAVO A. MADERO" ~ "09005",
      municipio == "VENUSTIANO CARRANZA" ~ "09017",
      TRUE ~ id_municipio_inegi
    )
  )

polos <- polos_clean |>
  select(
    cve_municipio,
    dependencia,
    treat_start
  ) |>
  drop_na() |>
  group_by(cve_municipio, dependencia) |>
  slice_min(treat_start, n = 1) |>
  distinct() |>
  ungroup()

return(polos)
}
fetch_employment_monthly <- function() {
  ruta <- "sftp://sasca_dom:Dir_cpe_*2025*@10.250.8.99/sasdata/F/ctirss/sasdatos/Esteban/empleo_polos"

  path <- paste0(
      ruta,
      ".csv"
    )  
  i <- 0
  a <- NULL
  while(i < 5) {
    # Try to read the file
    tryCatch({
      a <- read_csv(path)
      break  # If successful, exit the loop
    }, error = function(e) {
      i <<- i + 1
      if (i >= 5) {  # Limit the number of retries
        stop("Failed to read the file after multiple attempts.")
      }
      Sys.sleep(5)  # Wait for 5 seconds before retrying
    })
  }

  n_rows <- nrow(a)
  stopifnot(n_rows > 0)

  return(a)
}

open_municipios <- function(municipios_path) {
  browser()
  read_sf(municipios_path) |>
    clean_names()
}

clean_employment_monthly <- function(employment_data_raw, polos) {
  employment_data_clean <- employment_data_raw |>
    left_join(polos) |>
    drop_na(grupo) |>
    mutate(
      year = as.integer(str_sub(periodo, 1, 4)),
      # Remove the first four digits from periodo
      month = str_remove(
        periodo,
        "^\\d{4}"
      ),
      # Remove the last two digits from month
      month = str_remove(month, "\\d{2}$") |> as.integer(),
      date = ym(str_c(year, month, sep = "-"))
    )

  return(employment_data_clean)
}


make_balanced_panel <- function(employment_monthly) {

  employment <- employment_monthly
  rm(employment_monthly)

  balanced_panel <- employment |>
    distinct(cve_municipio, date, grupo) |>
    expand(cve_municipio, date, grupo)

  unbalanced_panel <- employment |>
    drop_na(ta, mean_wage, grupo) |>
    summarise(
      .by = c(cve_municipio, date, grupo),
      mean_wage = weighted.mean(mean_wage, ta),
      ta = sum(ta, na.rm = TRUE),
      firms = sum(firms, na.rm = TRUE)
    )


  tags <- employment |>
        distinct(
          cve_municipio,
          cve_entidad,
          dependencia,
          treat_start
        )
  
  rm(employment)

  employment_balanced <- balanced_panel |>
    left_join(unbalanced_panel) |>
    left_join(tags) |>
    arrange(date, cve_municipio, grupo) |>
    mutate(across(c(ta, firms), ~ replace_na(.x, 0)))

  rm(balanced_panel, unbalanced_panel, employment)

  return(employment_balanced)
}


prepare_did_data <- function(balanced_panel) {

  interest_groups <- c(38, 32, 41, 30, 39, 37, 50, 30, 31, 23, 25, 50, 34, 28, 32, 38, 35, 36)

  work <- balanced_panel |>
    mutate(
      treat_start = floor_date(treat_start, "month"),
      t = dense_rank(date),
      post = case_when(
        !is.na(treat_start) ~ as.numeric(date > treat_start),
        T ~ 0
      ),
      treated_group = as.numeric(grupo %in% interest_groups),
      treated_mun = as.numeric(!is.na(treat_start)),
      treat_sexenio = case_when(
        treat_start < ym("2024-09") ~ "AMLO",
        treat_start >= ym("2024-09") ~ "CSP"
    )
    ) |>
    arrange(
      date,
      cve_municipio,
      grupo
    )


  treat_g <- work |>
    distinct(date, t) |>
    rename(treat_start = date, treat_g = t)

  work <- work |>
    left_join(treat_g) |>
    mutate(
      treat_g = case_when(
        is.na(treat_start) ~ 1000,
        T ~ treat_g
      ),
      treat_t = t - treat_g
    )
  
  return(work)
}
