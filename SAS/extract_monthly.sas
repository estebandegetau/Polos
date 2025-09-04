options nocenter threads cpucount=16 sortsize=64G sumsize=64G mprint mlogic symbolgen;

/* libname slui '/sasdata/F/ctirss/sasdatos/Luis/'; */
libname slu    '/sasdata/F/ctirss/sasdatos/Compdata/PTFinales/';
libname outlib '/sasdata/F/ctirss/sasdatos/Esteban/';

%let directory=/sasdata/F/ctirss/sasdatos/Compdata/PTFinales/;

/* List files */
filename dirlist pipe "ls -1 &directory.pafinalmes*.sas7bdat";

data file_list;
  infile dirlist truncover;
  length filename full_periodo periodo $256 year $4;
  input filename $256.;
  full_periodo = scan(filename, -1, '/');                 /* e.g., pafinalmes20250331.sas7bdat */
  if lowcase(substr(full_periodo, length(full_periodo)-11)) = 'ant.sas7bdat' then delete;
  if index(lowcase(full_periodo), '_pre') > 0 then delete;

  periodo = scan(full_periodo, 1, '.');                    /* pafinalmesYYYYMMDD */
  periodo = substr(periodo, 11);                       /* YYYYMMDD */  /* Corrected comment */
  year    = substr(periodo, 1, 4);        /* YYYY */

  if input(year, 4.) < 2022 then delete;
run;

/* Display the file list for verification */
proc print data=file_list; run;

/* Define the processing macro FIRST */
%macro process_table(periodo, year);
  %local _rc;
  proc sql noprint;
    create table work.summary_&periodo as
    select 
      "&periodo"         as periodo    length=8,
      cve_mun_final      as cve_municipio,
      cve_ent_final      as cve_entidad,
      cve_subdel_final   as cve_subdelegacion,
      cve_del_final      as cve_del,
      gpo_final          as grupo,
      sexo,
      sum(pth)           as pth,
      sum(pti)           as pti,
      sum(ta)            as ta,
      sum(empresas3)     as firms,
      mean(sal_cierre)   as mean_wage,
      std(sal_cierre)    as sd_wage
    from slu.pafinalmes&periodo
    group by 
      cve_mun_final, cve_ent_final, cve_subdel_final, 
      cve_del_final, gpo_final, sexo
    ;
  quit;


  proc append base=outlib.consolidated_data data=work.summary_&periodo force; run;
  proc datasets lib=work nolist; delete summary_&periodo; quit;

%mend;




/* Create (or reset) the consolidated table with matching types */
proc datasets lib=outlib nolist; delete consolidated_data; quit;
proc sql;
  create table outlib.consolidated_data (
    periodo              char(8),
    cve_municipio     char(5),
    cve_entidad       num,
    cve_subdelegacion num,
    cve_del           num,
    grupo             num,
    sexo              num,
    ta                num,
    firms             num,
    mean_wage         num,
    sd_wage           num,
    pth               num,
    pti               num
  );
quit;


/* Drive the macro WITHOUT adding quotes to args */
data _null_;
    set file_list;
    /* Ensure correct formatting of arguments passed to the macro */
    call execute(cats('%process_table(', strip(periodo), ', ', strip(year), ');'));
run;

/* Check */
proc sql;
  select periodo sum(ta) as total_ta
  from outlib.consolidated_data
  group by periodo
  order by periodo;
quit;

/* Export */
proc export data=outlib.consolidated_data
  outfile="/sasdata/F/ctirss/sasdatos/Esteban/empleo_polos.csv"
  dbms=csv replace;
run;

