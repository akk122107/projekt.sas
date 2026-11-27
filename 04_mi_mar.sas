/* moj pkt 3b: model logitowy przy zalozeniu MAR imputacja wielokrotna
   (PROC MI metoda FCS + PROC LOGISTIC + PROC MIANALYZE) */

/* Reset opcji po ewentualnych bledach z poprzednich uruchomien w tej samej sesji */
options obs=max nosyntaxcheck;

/* Sciezka do folderu z danymi i 00_setup.sas - UWAGA ZIOMKI JEDYNA LINIA DO ZMIANY */
%let path = /workspaces/myfolder/projekt.sas;
%include "&path/00_setup.sas";


/* Imputacja wielokrotna metoda FCS
      - braki ma tylko Y_NEWDEPOSIT (1469 z 9992 obs., 14,7%),
        pozostale zmienne sa kompletne (AGE nie jest imputowana)
      - model imputacyjny: regresja logistyczna Y na wszystkich
        zmiennych modelu analitycznego + EDUCATION (zmienna pomocnicza)
      - m = 30 imputacji, 20 iteracji, ziarno &seed z 00_setup.sas */
proc mi data=proj.dane nimpute=30 seed=&seed out=proj.imp;
    class y_newdeposit contact house_loan poutcome education;
    fcs nbiter=20 plots=trace
        logistic(y_newdeposit = contact age house_loan poutcome education);
    var contact age house_loan poutcome education y_newdeposit;
run;


/* Ujednolicenie nazwy zmiennej z numerem imputacji */
proc sql noprint;
    select name into :impvar trimmed
    from dictionary.columns
    where libname='PROJ' and memname='IMP' and varnum=1;
quit;
%put KONTROLA: zmienna z numerem imputacji = &impvar;

%if %upcase(&impvar) ne _IMPUTATION_ %then %do;
    proc datasets lib=proj nolist;
        modify imp;
        rename &impvar = _Imputation_;
    quit;
%end;


/*  Model logitowy na kazdym z 30 uzupelnionych zbiorow
      Kategoria referencyjna CONTACT = 2 (kanal B), wiec wspolczynnik
      przy CONTACT = 1 jest bezposrednio roznica beta1 - beta2 (A vs B) */
ods exclude all;
proc logistic data=proj.imp;
    by _Imputation_;
    class contact (ref='2') house_loan (ref='yes') poutcome (ref='unknown') / param=ref;
    model y_newdeposit(event='1') = contact age house_loan poutcome / covb;
    ods output ParameterEstimates=proj.mi_pe CovB=proj.mi_covb;
run;
ods exclude none;


/* Laczenie wynikow regulami Rubina
      Wg przykladu SAS: https://support.sas.com/kb/68/418.html */
proc mianalyze parms(classvar=classval)=proj.mi_pe
               covb(effectvar=stacking)=proj.mi_covb;
    class contact house_loan poutcome;
    modeleffects intercept contact age house_loan poutcome;
    ods output ParameterEstimates=proj.mi_params
               VarianceInfo=proj.mi_varinfo;
run;

title "MAR (MI FCS, m=30) - polaczone oszacowania parametrow, ref contact=2";
proc print data=proj.mi_params noobs;
run;

title "MAR (MI) - informacja o wariancji: RIV, FMI, efektywnosc wzgledna";
proc print data=proj.mi_varinfo noobs;
run;


/* Podsumowanie kontrastu A vs B
      Ten sam format co proj.mcar_summary (do osoby 3) - do tabeli w pkt 4.
      Przedzial ufnosci z MIANALYZE przeliczony na iloraz szans */
data proj.mi_summary;
    length Model $40;
    set proj.mi_params;
    where Parm = 'contact' and contact = '1';
    Model    = 'MAR (MI FCS, m=30)';
    Beta     = Estimate;
    SE       = StdErr;
    P_value  = Probt;
    OR       = exp(Beta);
    Lower_CI = exp(LCLMean);
    Upper_CI = exp(UCLMean);
    keep Model Beta SE P_value OR Lower_CI Upper_CI;
    format Beta SE 10.4 P_value pvalue8.4 OR Lower_CI Upper_CI 10.4;
run;

title "Podsumowanie kontrastu A vs B - MAR (imputacja wielokrotna)";
proc print data=proj.mi_summary noobs;
run;
title;

/* Zamkniecie wydruku PDF otwartego w 00_setup.sas */
ods pdf close;
