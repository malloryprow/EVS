#!/bin/ksh
#*************************************************************************
# Purpose: Process/prepare ECME analysis files and ensemble member files
#
# Updated: 05/21/2025 by L. Gwen Chen (lichuan.chen@noaa.gov)
#          11/16/2023 by Binbin Zhou, Lynker@EMC/NCEP
#*************************************************************************
set -x

CDATE=$1  # day+running init hour
ihour=$2
fhr_beg=${3:-0}
fhr_end=${4:-360}
inithour=t${ihour}z

cd $WORKtask

#########################################################
# Set date variables to process CDATE data
#########################################################
tdate=$($NDATE 0 $CDATE | cut -c1-8)
yyyymmdd=$tdate
mm=${tdate:4:2}
dd=${tdate:6:2}
ymdh=${yyyymmdd}${ihour}
imdh=${mm}${dd}${ihour}
echo "Date to copy is $yyyymmdd"

get_ecme='yes'

if [ "$get_ecme" = 'yes' ] ; then
  tmpDir=$WORKtask/ecmetmp
  mkdir -p $tmpDir

  # Pattern for DCD analysis (f000)
  pat0=${tmpDir}/pattern.file0.${ihour}
  printf '%s\n' \
    ':10U:' \
    ':10V:' \
    ':U:kpds5=131:kpds6=100:kpds7=850:' \
    ':V:kpds5=132:kpds6=100:kpds7=850:' \
    ':U:kpds5=131:kpds6=100:kpds7=250:' \
    ':V:kpds5=132:kpds6=100:kpds7=250:' \
    ':GH:kpds5=156:kpds6=100:kpds7=500:' \
    ':GH:kpds5=156:kpds6=100:kpds7=700:' \
    ':GH:kpds5=156:kpds6=100:kpds7=1000:' \
    ':T:kpds5=130:kpds6=100:kpds7=500:' \
    ':T:kpds5=130:kpds6=100:kpds7=850:' \
    ':2T:' \
    ':TCC:' \
    ':MSL:' \
    ':2D:' > ${pat0}

  # Combined surface + upper-air pattern for E1E -> grid4
  pat_atmos=${tmpDir}/pattern.atmos.${ihour}
  printf '%s\n' ':10U:' ':10V:' ':2T:' ':TCC:' ':MSL:' ':2D:' > ${pat_atmos}
  for var in ':U:kpds5=131:kpds6=100' ':V:kpds5=132:kpds6=100' ':GH:kpds5=156:kpds6=100' ':T:kpds5=130:kpds6=100' ':R:kpds5=157:kpds6=100' ; do
    for level in 50 100 200 300 400 500 700 850 925 1000 ; do
      echo "${var}:kpds7=${level}" >> ${pat_atmos}
    done
  done

  # Combined APCP + Snow pattern for E1E -> grid4_apcp
  pat_apcp=${tmpDir}/pattern.apcp.${ihour}
  printf '%s\n' ':TP:' ':SF:' > ${pat_apcp}

  hourinc=$fhr_beg
  while [ ${hourinc} -le ${fhr_end} ] ; do
    vymdh=$(${NDATE} ${hourinc} ${ymdh})
    vmdh=${vymdh:4:6}
    h3=${hourinc}
    typeset -Z3 h3

    #*************************************************************************
    # 1. Retrieve required fields from ECME's DCD analysis files (f000 only)
    #*************************************************************************
    if [ ${hourinc} -eq 0 ] ; then
      DCD=${DCOMINecmwf}/$yyyymmdd/wgrbbul/ecmwf/DCD${imdh}00${vmdh}00${ECMWF_FILE_EXT}
      if [ -s $DCD ] ; then
        $WGRIB $DCD | grep -F -f ${pat0} | $WGRIB -i -grib $DCD -o $WORKtask/ecmanl.t${ihour}z.grid3.f000.grib1
        chmod 640 $WORKtask/ecmanl.t${ihour}z.grid3.f000.grib1
        chgrp rstprod $WORKtask/ecmanl.t${ihour}z.grid3.f000.grib1
        if [ "$SENDCOM" = "YES" ] ; then
          if [ -s $WORKtask/ecmanl.t${ihour}z.grid3.f000.grib1 ] ; then
            cp -v $WORKtask/ecmanl.t${ihour}z.grid3.f000.grib1 $COMOUTecme/ecmanl.t${ihour}z.grid3.f000.grib1
            chmod 640 $COMOUTecme/ecmanl.t${ihour}z.grid3.f000.grib1
            chgrp rstprod $COMOUTecme/ecmanl.t${ihour}z.grid3.f000.grib1
          fi
        fi
      else
        echo "WARNING: $DCD is not available"
        if [ "$SENDMAIL" = "YES" ] ; then
          export subject="ECME Data Missing for EVS ${COMPONENT}"
          echo "Warning: No ECME data for ${ymdh}" > mailmsg
          echo "Missing file is $DCD" >> mailmsg
          echo "Job ID: $jobid" >> mailmsg
          cat mailmsg | mail -s "$subject" $MAILTO
        fi
      fi
    fi

    #*************************************************************************
    # 2. Single-pass E1E inventory -> extract atmos + apcp subsets for 50 mbrs
    #*************************************************************************
    E1E=${DCOMINecmwf}/$yyyymmdd/wgrbbul/ecmwf/E1E${imdh}00${vmdh}00${ECMWF_FILE_EXT}
    if [ ! -s $E1E ] ; then
      echo "WARNING: $E1E is not available"
      if [ "$SENDMAIL" = "YES" ] ; then
        export subject="ECME Data Missing for EVS ${COMPONENT}"
        echo "Warning: No ECME data for ${ymdh}" > mailmsg
        echo "Missing files are in $E1E" >> mailmsg
        echo "Job ID: $jobid" >> mailmsg
        cat mailmsg | mail -s "$subject" $MAILTO
      fi
    else
      inv_e1e=${tmpDir}/E1E.${hourinc}.inv
      $WGRIB $E1E > ${inv_e1e}

      grep -F -f ${pat_atmos} ${inv_e1e} | $WGRIB -i -grib $E1E -o ${tmpDir}/E1E_atmos.${hourinc}
      grep -F -f ${pat_apcp}  ${inv_e1e} | $WGRIB -i -grib $E1E -o ${tmpDir}/E1E_apcp.${hourinc}
      chmod 640 ${tmpDir}/E1E_atmos.${hourinc} ${tmpDir}/E1E_apcp.${hourinc}
      chgrp rstprod ${tmpDir}/E1E_atmos.${hourinc} ${tmpDir}/E1E_apcp.${hourinc}

      # Cache subset inventories once instead of re-scanning 50x per file
      $WGRIB ${tmpDir}/E1E_atmos.${hourinc} > ${tmpDir}/E1E_atmos.${hourinc}.inv
      $WGRIB ${tmpDir}/E1E_apcp.${hourinc}  > ${tmpDir}/E1E_apcp.${hourinc}.inv

      mbr=1
      while [ ${mbr} -le 50 ] ; do
        m2=$mbr
        typeset -Z2 m2

        out_atmos=$WORKtask/ecme.ens${m2}.t${ihour}z.grid4.f${h3}.grib1
        out_apcp=$WORKtask/ecme.ens${m2}.t${ihour}z.grid4_apcp.f${h3}.grib1

        grep -F "forecast ${mbr}:" ${tmpDir}/E1E_atmos.${hourinc}.inv | $WGRIB -i -grib ${tmpDir}/E1E_atmos.${hourinc} -o ${out_atmos}
        grep -F "forecast ${mbr}:" ${tmpDir}/E1E_apcp.${hourinc}.inv  | $WGRIB -i -grib ${tmpDir}/E1E_apcp.${hourinc}  -o ${out_apcp}
        chmod 640 ${out_atmos} ${out_apcp}
        chgrp rstprod ${out_atmos} ${out_apcp}

        if [ "$SENDCOM" = "YES" ] ; then
          if [ -s ${out_atmos} ] ; then
            cp -v ${out_atmos} $COMOUTecme/ecme.ens${m2}.t${ihour}z.grid4.f${h3}.grib1
            chmod 640 $COMOUTecme/ecme.ens${m2}.t${ihour}z.grid4.f${h3}.grib1
            chgrp rstprod $COMOUTecme/ecme.ens${m2}.t${ihour}z.grid4.f${h3}.grib1
          fi
          if [ -s ${out_apcp} ] ; then
            cp -v ${out_apcp} $COMOUTecme/ecme.ens${m2}.t${ihour}z.grid4_apcp.f${h3}.grib1
            chmod 640 $COMOUTecme/ecme.ens${m2}.t${ihour}z.grid4_apcp.f${h3}.grib1
            chgrp rstprod $COMOUTecme/ecme.ens${m2}.t${ihour}z.grid4_apcp.f${h3}.grib1
          fi
        fi
        mbr=$((mbr + 1))
      done

      rm -f ${inv_e1e} ${tmpDir}/E1E_atmos.${hourinc}* ${tmpDir}/E1E_apcp.${hourinc}*
    fi

    hourinc=$((hourinc + 12))
  done

fi # get_ecme
