
/********************************************************************
 * File: append_monthly.sas
 * Purpose:
 *   Summarize ONLY the most recent monthly dataset listed in WORK.FILE_LIST
 *   and append the resulting rows to a consolidated CSV:
 *       empleo_polos.csv
 *
 * Assumptions:
 *   1) You already have a dataset WORK.FILE_LIST with a column `filename`
 *      that contains absolute paths to monthly .sas7bdat files, e.g.:
 *         /sasdata/F/ctirss/sasdatos/Compdata/PTFinales/pafinalmes202401.sas7bdat
 *      (You can also let this script rebuild FILE_LIST if needed.)
 *   2) Filenames follow a pattern embedding the period (e.g., YYYYMM or YYYYMMDD).
 *   3) Summarization matches your `process_table()` logic from extract_monthly.sas.
 *
 * Notes:
 *   - The script will detect the "latest" file using the largest numeric period
 *     parsed from each file name. If it cannot parse a period, it will fall back
 *     to shell sorting by modification time (`ls -t`) to pick the newest.
 *   - It will avoid double-appending if that period is already present
 *     in empleo_polos.csv (requires that the summary includes a numeric `periodo`).
 ********************************************************************/

/*==============================
= User configuration section   =
==============================*/

/* Directory that contains the monthly .sas7bdat files */
%let directory = /sasdata/F/ctirss/sasdatos/Compdata/PTFinales;

/* Output directory for the consolidated CSV */
%let outdir    = /sasdata/F/ctirss/sasdatos/Esteban;

/* Consolidated CSV filename (full path) */
%let out_csv   = &outdir./empleo_polos.csv;

/* Libref to read monthly datasets (points to &directory) */
%let inlibref  = src;

/* Temporary libref to stage CSV -> SAS dataset and back */
%let outlibref = outlib;

/* Name of the SAS dataset (in &outlibref) used while handling the CSV */
%let outdata   = empleo_polos;

/*==============================
= Safety / performance options =
==============================*/
options nocenter mprint mlogic symbolgen;
options threads cpucount=16;
options sortsize=4G sumsize=4G;

/*==============================
= (Optional) Rebuild FILE_LIST  =
= if it doesn't exist already   =
==============================*/
%macro ensure_file_list;
  %if %sysfunc(exist(work.file_list)) = 0 %then %do;
    %put NOTE: WORK.FILE_LIST not found. Rebuilding from &directory..;
    filename dirlist pipe "ls &directory./pafinalmes*.sas7bdat";
    data work.file_list;
      infile dirlist truncover;
      length filename $256;
      input filename $256.;
      /* Drop files that end with 'ant.sas7bdat' */
      if lowcase(substr(filename, length(filename)-length('ant.sas7bdat')+1)) = 'ant.sas7bdat' then delete;
    run;
  %end;
%mend;
%ensure_file_list

/*==============================
= Parse candidate periods       =
==============================*/
data work._file_candidates;
  set work.file_list;
  length base $128 dsname $128;
  /* Extract base file name without directories */
  base   = scan(filename, -1, '/');
  /* Dataset name is everything before the first dot */
  dsname = scan(base, 1, '.');

  /* Parse a numeric period (YYYYMM or YYYYMMDD) from the base name.
     We keep the LAST run of 6-8 digits in the name. */
  length period_str $12;
  retain _re prx;
  if _n_=1 then do;
    _re = '/(\d{6,8})(?!.*\d)/o'; /* last run of 6-8 digits */
    prx = prxparse(_re);
  end;
  if prxmatch(prx, base) then do;
    period_str = prxposn(prx, 1, base);
    periodo    = input(period_str, best.);
  end;
  else do;
    periodo = .;
  end;
run;

/* Find the latest candidate by parsed periodo */
proc sort data=work._file_candidates out=work._sorted_candidates;
  by descending periodo;
run;

/* If periodo parsed successfully in at least one row, pick the top one.
   Else, fall back to `ls -t` to pick by mtime. */
%macro pick_latest_file;
  %local latest_file latest_ds rc;
  %let latest_file=;
  %let latest_ds=;

  %let dsid = %sysfunc(open(work._sorted_candidates(i)));
  %let nobs = %sysfunc(attrn(&dsid, nobs));
  %let rc   = %sysfunc(close(&dsid));

  %if &nobs > 0 %then %do;
    data _null_;
      set work._sorted_candidates(obs=1);
      call symputx('latest_file', filename, 'g');
      call symputx('latest_ds'  , dsname  , 'g');
      call symputx('latest_period', periodo, 'g');
    run;
  %end;
  %else %do;
    %put NOTE: Could not parse numeric period. Falling back to mtime order (ls -t).;
    filename latest pipe "ls -t &directory./pafinalmes*.sas7bdat | head -1";
    data _null_;
      infile latest truncover;
      length fn $256 base $128;
      input fn $256.;
      base = scan(fn, -1, '/');
      call symputx('latest_file', fn, 'g');
      call symputx('latest_ds'  , scan(base,1,'.'), 'g');
    run;
  %end;

  %if %length(&latest_file)=0 %then %do;
    %put ERROR: No monthly file was found in &directory.. Aborting.;
    %abort cancel;
  %end;

  %put NOTE: Latest monthly file selected: &latest_file;
  %put NOTE: Latest dataset name         : &latest_ds;
  %if %symexist(latest_period) %then %put NOTE: Parsed periodo                : &latest_period;;
%mend;
%pick_latest_file

/*==============================
= Define libnames               =
==============================*/
libname &inlibref  "&directory.";
libname &outlibref "&outdir.";

/*==============================
= Summarization macro           =
= (Adapted from process_table)  =
==============================*/
/*
  This macro mirrors your `process_table(periodo, year)` aggregation but
  generalizes it to any input dataset (&ds_in) and writes to &ds_out.
  IMPORTANT: We write a **numeric** `periodo` (no quotes) using &latest_period,
             matching your duplicate-append guard.
*/
%macro summarize(ds_in=, ds_out=);
  %if %symexist(latest_period) %then %do;
    %let _periodo_macro = &latest_period;
  %end;
  %else %do;
    %let _periodo_macro = .;
  %end;

  proc sql;
    create table &ds_out as
    select 
      &_periodo_macro      as periodo length=8,
      cve_mun_final        as cve_municipio,
      cve_ent_final        as cve_entidad,
      cve_subdel_final     as cve_subdelegacion,
      cve_del_final        as cve_del,
      gpo_final            as grupo,
      sexo,
      sum(pth)             as pth,
      sum(pti)             as pti,
      sum(ta)              as ta,
      sum(empresas3)       as firms,
      mean(sal_cierre)     as mean_wage,
      std(sal_cierre)      as sd_wage
    from &ds_in
    group by 
      cve_mun_final, cve_ent_final, cve_subdel_final, 
      cve_del_final, gpo_final, sexo
  ;
  quit;
%mend;

/*==============================
= Build input DS reference      =
==============================*/
%let latest_in_ds = &inlibref..&latest_ds;

/* Confirm the dataset exists */
%macro _assert_ds(ds);
  %if %sysfunc(exist(&ds)) = 0 %then %do;
    %put ERROR: Dataset &ds not found. Aborting.;
    %abort cancel;
  %end;
%mend;
%_assert_ds(&latest_in_ds);

/*==============================
= Run summarization             =
==============================*/
%let _summary_tmp = work._summary_latest;
%summarize(ds_in=&latest_in_ds, ds_out=&_summary_tmp);

/* Ensure `periodo` exists (numeric); if not, try to add it from macro var */
%macro _ensure_periodo(ds);
  %local dsid varnum rc;
  %let dsid = %sysfunc(open(&ds,i));
  %let varnum = %sysfunc(varnum(&dsid, periodo));
  %let rc = %sysfunc(close(&dsid));
  %if &varnum = 0 %then %do;
    %if %symexist(latest_period) %then %do;
      data &ds;
        set &ds;
        periodo = &latest_period;
      run;
    %end;
    %else %do;
      %put WARNING: `periodo` not found and cannot be inferred. Duplicate-append protection will be disabled.;
    %end;
  %end;
%mend;
%_ensure_periodo(&_summary_tmp);

/*==============================
= Load existing CSV (if any)    =
==============================*/
%let _csv_exists = 0;
%macro _fileexist(fname);
  %sysfunc(fileexist(&fname))
%mend;
%let _csv_exists = %_fileexist(&out_csv);

%if &_csv_exists %then %do;
  proc import datafile="&out_csv"
    out=&outlibref..&outdata
    dbms=csv replace;
    guessingrows=max;
  run;
%end;
%else %do;
  /* If CSV doesn't exist, create an empty shell with same structure as summary */
  proc sql noprint;
    create table &outlibref..&outdata like &_summary_tmp;
  quit;
%end;

/*==============================
= Skip append if already there  =
==============================*/
%let _skip_append = 0;
%if %symexist(latest_period) %then %do;
  proc sql noprint;
    select count(*) into :_already from &outlibref..&outdata
    where periodo = &latest_period;
  quit;
  %if &_already > 0 %then %do;
    %let _skip_append = 1;
    %put NOTE: Period &latest_period already found in &outdata. Skipping append.;
  %end;
%end;

/*==============================
= Append and re-export CSV      =
==============================*/
%if &_skip_append = 0 %then %do;
  proc append base=&outlibref..&outdata
              data=&_summary_tmp force;
  run;
  %if &syserr ne 0 %then %do;
    %put ERROR: PROC APPEND failed with SYSERR=&syserr. Aborting export.;
    %abort cancel;
  %end;
%end;

/* Export back to CSV (overwrite) */
proc export data=&outlibref..&outdata
  outfile="&out_csv"
  dbms=csv replace;
run;

%put NOTE: append_monthly.sas (with process_table logic) completed successfully.;
