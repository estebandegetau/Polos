estimate_sunab <- function(data) {
  data |>
    filter(date < ym("2025-01")) |> 
    drop_na(grupo) |>
    feols(
        c(ta, firms, mean_wage) ~ sunab(treat_g, t, bin.rel = "bin::3") | cve_municipio + cve_entidad + t + grupo
    )
}

estimate_sunab_long_term <- function(data) {
  data |>
    drop_na(grupo) |>
    feols(
        c(ta, firms, mean_wage) ~ sunab(treat_g, t, bin.rel = "bin::6") | cve_municipio + cve_entidad + t + grupo
    )
}