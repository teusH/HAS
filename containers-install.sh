#!/bin/bash

# script will install, update or purge a range of docker containers
# check configuration initialisation array DOCKERS for configuration details of a container
#
# Need for bash debugger? use bash -d This_Script_File_Name or first install basdb:
#  0. know your bash version: bash --version and see https://sourceforge.net/projects/bashdb/files/
#  1. e.g. https://sourceforge.net/projects/bashdb/files/bashdb/5.2-1.2.0/bashdb-5.2-1.2.0.tar.bz2/download
#  2. unpack package: tar xf bashdb-5.2-1.2.0.tar.bz2
#  3. install: chdir bashdb-5.2-1.2.0 ; ./configure && make && sudo make install && chdir .. && rm -rf bashdb-5.2-1.2.0/ 

# Copyright (C) 2026, Teus Hagen, the Netherlands
# Open Source Initiative  https://opensource.org/licenses/RPL-1.5
#
#   Unless explicitly acquired and licensed from Licensor under another
#   license, the contents of this file are subject to the RECIPROCAL PUBLIC
#   LICENSE ("RPL") Version 1.5, or subsequent versions as allowed by the RPL,
#   and You may not copy or use this file in either source code or executable
#   form, except in compliance with the terms and conditions of the RPL.
#
#   All software distributed under the RPL is provided strictly on an "AS
#   IS" basis, WITHOUT WARRANTY OF ANY KIND, EITHER EXPRESS OR IMPLIED, AND
#   LICENSOR HEREBY DISCLAIMS ALL SUCH WARRANTIES, INCLUDING WITHOUT
#   LIMITATION, ANY WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR
#   PURPOSE, QUIET ENJOYMENT, OR NON-INFRINGEMENT. See the RPL for specific
#   language governing rights and limitations under the RPL.

# Alternative containers? Use Google to find standard docker container installation details.
VERSION=$(echo  '$Revision: 5.18 $ $Date: 2026/12/18 14:41:35 $' | awk '{ printf("V%s_%s", $2,$5);}')
#
#if [ -n "${_Dbg_DEBUGGER_LEVEL}" ] ; then echo "BASH DEBUG MODE" 1>&2 ; fi
SCRIPT=$(basename $0)
#export LANG=en_GB.UTF-8             # require GB language messages
#export LANGUAGE=en                  # text output language
# debug mode. Echo only the actions. Just for security
# define default logging level
MSG=NOTICE                           # defaut message level: be very versatyle
# installion logging file 
TMP_DIR=/var/tmp/DocInst_
if [ -n "${DEBUG}" ]                 # define 'DEBUG=echo' : showing all bash commands
then
    MSG=DEBUG
    set -x
else                                 # clean up old temporary used dirs
    find $(dirname "$TMP_DIR") -maxdepth 1 -name 'DocInst_*' -a -type d -a -exec rm -rf '{}' ';'
fi
TMP_DIR=$(mktemp -d ${TMP_DIR}XXXXXXXXXX)         # directory for temporary files
TMP_LOG="$(pwd)/LOG-RUN_${SCRIPT/%\.sh/.log}"     # save logging of the work done
if [ -s "$TMP_LOG" ]
then                                 # clean up if elder as one week
    find $TMP_LOG -mtime +7 -a -exec rm -f "{}" ';'
fi
METERING=${METERING:-on}             # turn timing logging on/off
# no progress bar show: yes/none
NOPROGRESS=                          # default turned on
[ -n "${_Dbg_DEBUGGER_LEVEL}" ] && NOPROGRESS=yes # in bashdb modus the bar makes no sense

CONTAINERS=                          # unordered list of services/containers to install
DEAMONS=

CURSOR=1:1                           # default last cursor position in window
function CURSOR_POS() {              # get current cursor position line;col
  local pos
  IFS='[;' read -p $'\e[6n' -d R -a pos -rs || echo "failed with error: $? ; ${pos[*]}"
  printf -v "$1"  "${pos[1]}:${pos[2]}"
}
CURSOR_POS CURSOR
HOSTIP=""                            # server ip address for container webUI access
function HOSTIP() {                  # detect external IP4 nr of this host
   if [ -n "$HOSTIP" ] ; then echo "$HOSTIP" ; return 0 ; fi
   HOSTIP=$(ifconfig | awk '/inet 1[09]/{ print $2; }' | sort -r | head -1)
   if ! echo "${HOSTIP:-localhost}" | grep -q -P '([0-9]{1,3}\.){3}[0-9]{1,3}'
   then
       echo localhost ; HOSTIP=localhost
       return 1
   fi
   return 0
}
HOSTIP                               # cache (remote) host IP4 nr. dflt localhost
HOSTNAME=$(hostname)                 # internal hostname for e.g. docker containers
if [ -z "$HOSTNAME" ] || ! grep -q "[^a-zA-Z]$HOSTNAME[^a-zA-Z]" /etc/hosts
then HOSTNAME="$HOSTIP"              # DNS lookup local connect for docker containers
fi

# check if there is a controlling tty
function TTY() {                     # disable coloring and progress metering
    ([ -z "${MSG/DEBUG/}" ] || [ -z "$(tty)" ] ) && return 1
    return 0                         # if no /dev/tty (no xterm) disable as well
}
if ! TTY ; then TMP_LOG=/dev/null ; fi # disable logging to tty if no console
# check if text coloring and cursor management can be used
function XTERM() {
    if TTY 
    then
        if echo ${TERM:-none} | grep -q xterm && (( $(tput colors) >= 128 ))
        then  return 0
        fi
    fi
    return 1
}

# Default list of containers is CONTAINERS
DEFAULTS="mosquitto zigbee2mqtt homeassistant wud go2rtc"
# home directory of containers. Directory where all docker conatiners reside and user homes
# DOCKERDIR=/opt                     # usual default for docker containers
DOCKERDIR=/opt/containers            # docker containers homes directory
# backup directory. Suggest to use remote NAS or autofs to remote disk
BACKUP_DIR=${DOCKERDIR}/backups
# containers to be restored          # used via the restore script option
declare -A ARCHIVED
# operational mode of operating e.g. purge or delete container(s), install or update container(s)
# will purge docker if no container images are found
MODE=UPDATE
VERBOSE=/dev/stderr                  # channel for messages. Default on /dev/stderr
# keep track of installed services and docker containers
declare -A INSTALLED
# docker interactions via sudo or via dockers group permission SUDO is empty
SUDO='sudo '  # default via sudo command
if groups | grep -q " docker "       # docker CLI command works for this USER
then
    SUDO=
fi

# just to make messages and logging colorfull
# some tput options
# black     0
# red       1
# green     2
# yellow    3
# blue      4
# magenta   5
# cyan      6
# white     7
# setab     background
# setaf     foreground
# sgr0      normal
# bold      bold
# italic    sitm
# smul      start underline
# rmul      stop underline
# el        clear to end of line
if XTERM ; then                       # text coloring van be used
    Bold="$(tput bold)"               # bold
    Fained="$(tput dim)"              # Fained
    Italic="$(tput sitm)"             # Italic
    Under="$(tput smul)"              # Underlined

    Black="${Bold}$(tput setaf 16)"   # Black
    Red="${Bold}$(tput setaf 196)"    # Red
    Green="${Bold}$(tput setaf 22)"   # Green
    Yellow="${Bold}$(tput setaf 226)" # Yellow
    Blue="${Bold}$(tput setaf 4)"     # Blue
    Purple="${Bold}$(tput setaf 125)" # Purple
    Cyan="${Bold}$(tput setaf 6)"     # Cyan
    White="${Bold}$(tput setaf 15)"   # White
    Gray="${Bold}$(tput setaf 8)"     # Gray
    RedWhite="$(tput setab 196)${Bold}${White}" # bold white on red

    # reset
    Reg="$(tput setaf 9)"             # Regular color off
    Reset="$(tput sgr0)"              # Text color reset
    El="$(tput el)"                   # clear to end of line
    Cuu1="$(tput el)"                 # up one line
fi

# exit and interrupt handling
# Define info function on exit
function CLEANUP::success() {
  rm -rf ${TMP_DIR}                   # clean up log files
  [ -n "${Reset}" ] && (( ${#INSTALLED[@]} > 0 )) && return 0
}

function CLEANUP::failure() {         # show error files
  MESSAGE STATE "ABORTED"
  for F in ${TMP_DIR}/*
  do
      if [ -z "${F/%*errors/}" ] && [ -s "${F}" ]
      then
          MESSAGE ERR "See for failures the error file $F."
      else
          rm -rf "$F"
      fi
  done
  return 1
}

# cleanup logging and show saved error log files
SUBshell=$$                                # flag which shell or subshell we are running
function CLEANUP() {
  declare -i RTS=${1:-$?}
  [ "$SUBshell" != "$$" ] && return 0      # do not if in subshell
  if [ $RTS -eq 0 ]; then
    CLEANUP::success
  else
    CLEANUP::failure
  fi
  
  #local POS ; CURSOR_POS POS
  #for (( i=${POS/:*/} ; i <= ${CURSOR/:*/} ; i++ )) ; do echo ; done
  [ -n "$BARinit" ] && BAR::RESET          # should not happen
  [ -n "$(tty)" ] && tput cud1
  if (( $RTS > 0 ))
  then
      MESSAGE FAIL "Failed on $RTS packages"
  # else MESSAGE OK "DONE"
  fi
  if [ "$TMP_LOG" != /dev/null ] && [ -s "$TMP_LOG" ]
  then
      MESSAGE INFO "Installation logging saved in ${Blue}$TMP_LOG${Reset}."
  fi
  if [ -n "$(tty)" ]
  then
      tput ed
      CURSOR_POS CURSOR                     # save cursor position for restore
      #echo "Cleanup pos 3: $CURSOR"
      tput cup ${CURSOR/:*/} 0 ; tput cud1 ; tput ed
  fi
}
# interrupt processing the script
function INTERRUPTED() {
    CURSOR_POS CURSOR
    BAR::RESET
}

trap CLEANUP EXIT                          # on exit cleanup saved messages
trap INTERRUPTED INT TERM                  # on interupt reset terminal

# log functionj for system usage information
function LOGGER() {
    local level=${1:-info} tag=${level}
    level=${level,,}
    if ! echo "$level" | grep -q -P '^(emerg|alert|crit|err|warning|notice|info|debug)$'
    then level=debug ; fi
    function clearESCs() {                 # remove tput coloring
        sed -e 's/[^[:print:]]\[[0-9;]*m*//g' -e 's/[^[:print:]](B//g'
    }
    logger --skip-empty --priority user.${level} --stderr --no-act \
           --tag "${SCRIPT/%\.sh/}.${tag}" "$(echo -e "$2" | clearESCs)" |& sed 's/^<[0-9]*>//' >>${TMP_LOG}  
}

# info and logging handler, be verbose of what is going on
declare -A LEVEL                           # information level for messages
LEVEL=( [EMERG]=7 [ALERT]=6 [CRIT]=5 [ERR]=4 [WARNING]=3 [NOTICE]=2 [INFO]=1 [DEBUG]=0
        [ALL]=0 [QUIET]=3 )

# messages show unprioritized messages or per priority level logging messages
# args: level, messages ...
function MESSAGE() {
    [ -n "$2" ] || [ -n "$1" ] || return 0 # skip empty messages
    local STR=${2} L=$1
    if [ -z "$2" ] ; then L=ALL ; fi
    if [ -z "${LEVEL[$L]}" ]
    then                                   # state of script progress messages
        [ -z "$(tty)" ] && return 0        # no tty: no global messages
        (( ${LEVEL[NOTICE]:-2} < ${LEVEL[$MSG]:-4} )) && return 0
        local COLOR
        case "${1^^}" in
                STATE|STATUS) COLOR="$(tput setab 123; tput setaf 0)${Bold}"
                ;;
                ERROR|FAIL*) COLOR="$(tput setab 225; tput setaf 9)${Bold}"
                ;;
                OK*) COLOR="$(tput setab 118; tput setaf 0)${Bold}"
                ;;
                *) COLOR="$(tput setab 254; tput setaf 0)${Bold}"
                ;;
        esac
        [ -z "${Reset}" ] && COLOR=""      # no support for coloring
        shift
                                           # center message
        L=4 ; [ -n "${Reset}" ] && L=$(( ($(tput cols)-40)/2 )) ; (( $L < 0 )) && L=0
        while [ -n "$1" ]
        do
            printf "%*s${COLOR} %*s %*s${Reset}\n" ${L:-4} "" $(( 20+(${#1}/2) )) "$1" $(( 20-(${#1}/2) )) "" >${VERBOSE}
            shift
        done
        return 0
    fi

    case ${LEVEL[${L^^}]:-None} in         # set color level and message
        7) L="${RedWhite}${L^^}${Reset}"
           STR="${Red}${Bold}${STR}${Reset}"
        ;;
        6) L="${Bold}${Red}${L^^}${Reset}"
           STR="${Black}${Bold}${STR}${Reset}"
        ;;
        5) L="${Bold}${Red}${L^^}${Reset}"
           STR="${Red}${STR}${Reset}"
        ;;
        4) L="${Red}${Bold}${L^^}${Reset}"
           STR="${Black}${Bold}${STR}${Reset}"
        ;;
        3) L="${Purple}${Bold}${L^^}${Reset}"
        ;;
        2) L="${Blue}${Bold}${L^^}${Reset}"
        ;;
        1) L="${Black}${L^^}${Reset}"
        ;;
        0) L="${Gray}${L^^}${Reset}"
        ;;
        *) return 1                               # do not show message
        ;;
    esac
    # show message when level is higher as quiet level
    if (( ${LEVEL[${1^^}]:-1} >= ${LEVEL[$MSG]:-4} ))   # level of publishing / versability level
    then
       if [ "${MSG^^}" = "${1^^}" ]
       then echo -e "$STR" >>${VERBOSE}
       else echo -e "${L}: $STR" >>${VERBOSE}
       fi
       LOGGER ${1,,} "$STR"
    fi
    # stop if level is equal or higher as critical level
    if (( ${LEVEL[$1]:-1} >= ${LEVEL[CRIT]:-5} )) # level of critical messages
    then
       CURSOR_POS CURSOR                          # save cursor position for restore
       MESSAGE FAIL "EXITING ON ERRORS"
       exit 1
    fi
}

# collect error messages
function ERRORS() {
    local F=${1//*\//}
    if [ -z "$F" ] ; then return 0 ; fi
    ( ! TTY ) && MESSAGE EMERG "DISCONTINUED. Exiting." # && exit 1
    if [ "$F" != errors ] && [ -s ${TMP_DIR}/"$F" ]
    then
        cat ${TMP_DIR}/"$F" >> ${TMP_DIR}/errors
    fi
    [ ! -s ${TMP_DIR}/"$F" ] && return 0
    rm -f ${TMP_DIR}/"$F"
    read -p "${Red}ERRORS${Reset} Hit just ${Blue}${Under}hit enter key to try again${Reset}." -s -t 10 ANONIMOUS || \
            MESSAGE EMERG "DISCONTINUED. Exiting."
    echo -e "${Cuu1}${El}" >$VERBOSE
    return 0
}

# ***********************************************************************
# ******* docker images and container CONFIGURATION definitions *********
# ***********************************************************************
# docker container configuration: docker image, name and directory
# Home Assistant configuration
# starts as deamon with default arguments restart:always, name, TimeZone, docker socket

# #######################  START progressBAR.sh routines to implement progress BAR:
# progress bar process
# print in virtual bottum window progress messages
# arg1 max seconds, arg2 prints per second, arg3 if TIMING print elapsed time
# arg3/4 use different title progress bar
function BAR::printbar() {     # print bar on bottom window
   tput sc                     # Save cursor position
   tput cup $(( LINES-1 )) 0   # Move to last row
   if [ -n "$1" ]
   then
       #tput setab 4; tput setaf 7  # Blue background, white text
       echo -n "$1"            # Print left aligned info
   fi
   tput el                     # Clear to end of line
   tput sgr0                   # Reset colors
   tput rc                     # Restore cursor position
}

function BAR::PRINT() {        # generate title, progress bar, eleapsed secs and print BAR
   set +x                      # do not print executed command in this co routine
   declare -i percent=100 secs=${2:-60} freq=${3:-4} parent=$4 cur=0 step=0
   (( secs < 30 )) && freq=8 ; (( secs > 100 )) && freq=3
   (( secs >= 30 )) && ((secs <= 100 )) && freq=$(( (710-5*secs)/70 ))
   # max seconds,frequency per second convert step to percentage
   step=$(( 10000/(${secs}+1)/(${freq}+1) ))
   local slp_time=$(bc <<< "scale = 2; 1/${freq}")
   # max seconds,frequency per second convert step to percentage
   step=$(( 10000/(${secs}+1)/(${freq}+1) ))
   local slp_time=$(bc <<< "scale = 2; 1/${freq}") cursecs=0
   local title="PROGRESS: " timing=$(date +%s) bckgrnd="$(tput setab 2; tput setaf 7)"
   declare -i STOP=0 VAL=1
   function BAR::stop() {
       STOP=1
   }
   trap BAR::stop SIGINT SIGTERM
   trap "" EXIT

   # calculate seconds to percentage max 100
   if [ -n "$1" ] ; then title="$1" ; fi

   local max="(expect $(bc <<< "min = ${secs}/60 ; print min , \"m\" ; scale = 1 ; print ${secs} - (min *60) ")s)"
   max="${max/0m/}"
   while (( cur <= (percent*220+step) ))    # start producing progress bar
   do
      (( $STOP == 1 )) && break   # stop bar stepping up
      declare -i  cols=$(tput cols)
      local bar elapsed
      elapsed=$(bc <<< "min = ${cursecs}/60 ; print min , \"m\" ; scale = 1 ; print ${cursecs} - (min *60) ")
      elapsed=${elapsed/#0m/}
      cols=$(( cols-${#title}-${#elapsed}-${#max}-7 ))
      printf -v bar "%$(( cur*cols/($percent*100)+1 ))s" " "
      cur+=${step}                # current percentage done
      # prepair to print the progress bar
      if (( ${#bar} > cols ))
      then
          if ! kill -USER1 $parent &>/dev/null # parent still alive?
          then
               return 1
          fi
          if (( $( bc <<< "$cursecs > $secs*1.1") > 0 ))
          then
              bckgrnd="$(tput setab 1; tput setaf 7)"
              VAL=3
          else
              bckgrnd="$(tput setab 181; tput setaf 0)"
              VAL=2
          fi
          max="${bckgrnd}$max"
          printf -v bar "%${cols}s" " "
      fi
      bar=$(echo "${bar}" | sed -e 's/ /#/g')  # color the bar
      bar="$(printf "[%-${cols}s]" "${bar}")"
      bar=$(echo "${bar}" | sed 's/#/▇/g')
      # print <title><bar><secs><max secs>
      bar="$(tput sgr0; tput bold)${title} $(tput setab 5; tput setaf 7)${bar} ${elapsed}s$(tput sgr0) ${max}"

      BAR::printbar "${bar}"      # print progress bar
      sleep ${slp_time}           # sleep a little while
      cursecs=$(bc <<< "scale = 1; ($cursecs + $slp_time)/1.0")
   done

   # ending the bar printing loop and subshell process
   trap "" SIGINT SIGTERM
   (( $(bc <<< "$cursecs > ($secs*1.2)") > 0 )) && VAL=4
   printf -v bar "       Elapsed time: %d seconds" $(( $(date +%s)-timing ))
   sleep 1
   BAR::printbar "$(tput sgr0; tput bold)${bckgrnd}$bar"
   sleep 2                        # give time to read
   BAR::printbar                  # empty line
   return $VAL
}

# show progress bar when notice level below N
function BAR::STOP() {            # stop progress bar
    local INTIME=""
    declare -i RTS=0 # subshell exit value
    # To Do: should use percentage
    if [ -n "$BARtiming" ]
    then
        BARtiming=$(bc <<< "($(date +%s.%2N) - $BARtiming +1)/1.0")
        [ "$METERING" = on ] && LOGGER INFO "Progress timing: ${BARtiming} seconds."
    fi
    if [ -n "$1" ] && [ -n "$BARtiming" ]
    then printf -v "$1" "%d" "$BARtiming"
    fi
    if [ -n "$BARrunning" ]
    then
        skill $BARrunning &>/dev/null
        sleep 2
        wait -n $BARrunning &>/dev/null # wait on subshell and collect results
        # undefined 0, 1: time<=100%, 2: time<110%, 3: time<120%, 4: time>=120%
        RTS=$?
        MESSAGE DEBUG "Subshell exited with value: $RTS, subshell pid: ${BARrunning:-undefined}."
        (( $RTS >= 127 )) && RTS=0 # interrupted
        unset BARrunning
    fi
    tput el                           # clear progress bar
    unset BARtiming
    return ${RTS}
}

# on exit close bar virtual window on bottom window
function BAR::RESET(){
    BAR::STOP
    tput csr 0 $(( $(tput lines)-1 )) # Reset scroll region
    tput rmcup                        # Exit alternate screen
    tput cnorm                        # Restore cursor exit 0
    unset BARinit
    #echo "call CLEANUP from BAR::RESET"
    CLEANUP
}

# progress bar initiated
function BAR::INIT() {
   #local posyx
   # do not run if no terminal is attached or  already initiated
   if ! echo $TERM | grep -q xterm || (( ${LEVEL[$MSG]:-3} >= ${LEVEL[QUIET]:-5} )) || ! [ -t 2 ]
   then return 0
   elif [ -n "$BARinit" ]
   then return 0
   fi

   #CURSOR_POS posyx
   #echo "BAR::INIT Cursor position: $posyx" >>@@
   tput csr 0 $(( $(tput lines)-2 ))    # initiate virtual window
   #tput cup $(( ${posyx/[;:]*/}-1 )) 2 ; tput el
   tput clear
   #tput setab 4; tput setaf 7  # Blue background, white text
   printf "%-$(( $(tput cols)-2 ))s" " " # Print left aligned info
   trap BAR::RESET SIGINT SIGTERM EXIT
   BARinit="true"
   unset BARrunning
}

# recalculated estimated progress time.
# returns recalculated seconds related to RPi 5 in arg2 variable
# Calculation is done percentage slower. Eg 200%: seconds (arg1) are multiplies with 2
# To Do: ref is RPi5 B, 8Mb mem, UTP connection and SD card
# To Do: SDcard or SSD mem speed may show an improvement of 20% - 40%!
declare -i BARfactor=0                # cache factor of calibration (percentage)
function BAR::secs() {                # calibrate seconds, optional arg2: docker
    local NET ARCH
    function BAR::net {               # get fasted HW interface to internet
        local V
        V=$(ping -c 3 -w 2 github.com | grep '^rtt' | sed -e 's/.*=[^\/]*\/[0-9\.]*\/\([^\.]*\).*/\1/')
        [ -z "$V" ] && return 1
        # using msec difference times correction factor 6
        echo "$((  (${V}-12)*6 ))"    # percentage of difference to ref situation
        return 0
    }

    if (( BARfactor == 0 ))
    then
        BARfactor=100                 # reference RPi5, usual SD card and 1G ethernet 
        
        ARCH=$(hostnamectl | grep -m 1 'Architecture: ' | sed 's/.*: //')
        if [ -f /sys/firmware/devicetree/base/model ]
        then ARCH+="/$( od --strings /sys/firmware/devicetree/base/model | cut -d ' ' -f 3,4,6)"
        else ARCH+="/desktop"
        fi
        # adjust to RPi model RPi (model B) To Do: improve use LOG file
        case "$ARCH" in
        Pi?5*)                         # RPi 5 Model B
            BARfactor=300 ;;
        Pi?4*)                         # RPi 4 Model B
            BARfactor=300 ;;
        Pi?3*)                         # RPi 3 Model B
            BARfactor=900 ;;
        x86-64/desktop|*)              # Intel desktop or default 100%
            BARfactor=100 ;;
        esac
        # script is run with bashdb, increase timing
        if [ -n "${_Dbg_DEBUGGER_LEVEL}" ] ; then BARfactor=$((2*${BARfactor})) ; fi
        # adjust to internet connectivity
        NET=$(BAR::net)
        if [ -n "$NET" ]
        then BARfactor=$(( ${NET}+${BARfactor} ))
        else MESSAGE WARNING "No internet connection: download packages delay neglected."
        fi
        # just info to recalibrate speed factor
        [ "$METERING" = on ] && LOGGER INFO "On $ARCH: speedfactor ${BARfactor}%."
    fi
    printf -v "$2" "%d" $(( ${BARfactor}*${1}/100 ))
    return 0
}

# show progress if run from terminal
# arg 1: max time setting in sec, arg2 freq per second 1..9,
# arg3/4: title, arg3: if arg3=TIMING
# do not show when level is high
function BAR::START() {         # start bar args: max sec, freq/sec, title, [TIMING]
   declare -i secs=${2:-60} freq=3
   BARtiming=$(date +%s.%2N)
   BAR::secs ${secs} secs
   [ "$METERING" = on ] && LOGGER INFO "Progress meter for ${1:-undefined} estimated time ${secs} seconds."
   [ -n "${NOPROGRESS}" ] && return 0           # do not show progress bar
   (( secs < 4 )) && return 0                   # time too short for a progress bar
   (( secs < 30 )) && freq=8 ; (( secs > 100 )) && freq=3
   (( secs >= 30 )) && ((secs <= 100 )) && freq=$(( (710-(5*secs))/70 ))
   BAR::INIT
   BAR::PRINT "${1:-  }" ${secs} ${freq} "$$" & # start USR1 signaler freq 3 per sec
   BARrunning=$!
   echo
   return 0
}
# #######################  END of progress BAR package

# ###########################
# install service or application via apt
function APT::install() {
    local SRVR RTS=0 APTS
    declare -i cnt=0
    for SRVR in $@
    do
        if [ -n "${SERVICES[$SRVR,APP]}" ]
        then
            for SRVR in ${SERVICES[$SRVR,APP]}
            do
                ! apt list --installed 2>/dev/null | grep -q "^$SRVR/" && APTS+="$SRVR " && cnt+=1
            done
        else
            ! apt list --installed 2>/dev/null | grep -q "^$SRVR/" && APTS+="$SRVR " && cnt+=1
        fi
    done
    APTS="${APTS/% /}" ; [ -z "$APTS" ] && MESSAGE INFO "Nothing to install." && return 0
    APT::UPGRADABLE && UPDATE_SYSTEM              # upgrade OS system if needed
    MESSAGE NOTICE "Installing OS (${APTS// /, }) packages.\nCan take a while..."
    BAR::START "OS install" $(( ${cnt} * 60 )) OS
    for SRVR in $APTS
    do
      case "${SRVR}" in
        https://*|file://*)
          MESSAGE INFO "Installing ${SRVR} OS package via bash script."
          # docker.com installs with bash file, debug with --dry-run
          curl -sSL ${SRVR} >${TMP_DIR}/install && \
              ${SUDO:-sudo} bash ${TMP_DIR}/install 2>&1 | \
              tee -a $TMP_DIR/install | grep -v '^+ sh -c'
        ;;
        *)                                   # default just SRVR name is used
          MESSAGE INFO "Installing ${SRVR} OS package via apt."
          LANGUAGE=en ${SUDO:-sudo} apt-get install $SRVR -y -qq 2>&1 | \
              sed -e 's/^\r//' -e 's/\r$//' -e 's/\r/\n/g' | \
              APT::show log=install priority=NOTICE filter="APT::filter"
        ;;
      esac
      if (( $? > 0 ))
      then
         ERRORS install                      # failure save errors messages
         BAR::STOP
         MESSAGE ALERT "APT: installation ${SRVR} failed.\nSee logging ${TMP_DIR}."
         exit 1
      fi
      MESSAGE NOTICE "Installed OS package ${SRVR}."
    done
    BAR::STOP # timing
    rm -f ${TMP_DIR}/install
    LOGGER NOTICE "Installed ${APTS// /, }."

    return $RTS
}

# filter function for apt upgrade logging. Support for LANGUAGE NL and UK/US
# display a compacted log of actions from apt command
# awk on RPi shows std IO buffering problems, gawk is used instead
function APT::filter() {
   if [ "$GAWK" != gawk ]                    # gawk not available, do not filter
   then cat
   else
        gawk '
      BEGIN { cur=":"; cnt=0; prt = 1; item = ""; timing = systime(); dkms = 0 ; db = 0 ;
          tty = system("tty >/dev/null");
      }
      function TPUT(str) { if (tty == 0) { printf("%s",str) } }

      /^Unpacking/||/^Hit:/||/Setting up/||/^Get:/||/^Extracting/{
          item = $0;
          sub("^.*Get:.*","Get",item); sub("^.*Ophalen:.*","Geraakt",item);
          sub("^.*Hit:.*","Get",item); sub("^.*Geraakt:.*","Ophalen",item);
          sub("^Unpacking.*","Unpacking",item);
          sub("^Setting up.*","Setting_up",item);
          sub("^Processing.*","Processing",item);
          sub("^Extracting.*","Extracting",item);
      }
      /^Hit/||/Setting.up/||/^Get/||/^Unpacking/||/^Processing/||/Extracting/{
          if ( item == "" ) { item = $1; gsub("[1-9]*:","",item)}
          if( item == cur ) { printf("%s%s: %d\n", "\033[A", item, ++cnt, "\033[K")}
          else              { cur = item; cnt = 0; printf("%s: %d%s\n", item, ++cnt, "\033[K");
                              item = "" ; prt = 0; }
          next;
      }
      /^Instellen/||/^Ophalen:/||/afhandelen van triggers/||/Bezig met uitpakken/{
          item = $0;
          sub("^.*afhandelen van triggers.*","afhandelen triggers",item);
          sub("^Bezig met uitpakken.*","Uitpakken",item);
          sub("^Instellen.*","Instellen",item);
          sub("^Ophalen.*","Ophalen",item);
      }
      /^Instellen/||/Ophalen:[1-9]/||/^Uitpakken/||/afhandelen van triggers/{
          if ( item == "" ) { item = $1; gsub("[1-9]*:","",item)}
          if( item == cur ) { printf("%s%s: %d\n", "\033[A", item, ++cnt, "\033[K")}
          else              { cur = item; cnt = 0; printf("%s: %d%s\n", item, ++cnt, "\033[K");
                              item = "" ; prt = 0; }
          next;
      }
      /.*can be upgraded.*to see.*/{ next ; }
      /^ . dkms: autoinstall for kernel/ { if (dkms++ > 0 ) printf("\n%s", $0);}
      /^Found:/ { print;}
      /^\(Database*\)/||/^\(Reading database*\)/||/^Fetched /{ db = 0 } # end of DB
      /^\(Database /||/^\(Reading database/||/^Fetched /{
          prt = 0; if ( db == 0 ) { printf("\n") }
          if ( db++ > 0 ) { printf("\033[A\033[K%s%s\n",$0,"\033[K");}
      }
      /^Adding boot/||/^[dD]one/ {  printf("\n"); prt += 1; next;}
      /^Running module/||/^  *- .*riginal module/||/^ - Installation/||/^depmod\.\./||/^$/{ next ; }
      /^Reading package lists/||/Building dependency tree/||/Reading state information/||/packages can be upgraded/{
          print; fflush(); next;
      }
      { if( prt ) { print; fflush(); } }
      END {
          timing = systime()-timing ;
          printf("\nApt updating time: %d minutes and %d seconds\n",timing/60, timing%60);
      }
    '
   fi
   return $?
}

# filter output and log
function APT::show() {
    # function [ArchiveFileName priority filter channel, dflts: /dev/null 
    local log=/dev/null priority=ERR filter=cat channel=${VERBOSE:-/dev/stderr}
    while  [ -n "$1" ]
    do
       case "$1" in
       filter=*)   filter="${1/*=/}"         # function to filter logging
       ;;
       channel=*)  channel="${1/*=/}"        # output channel file, null or std/err
       ;;
       log=*)   log="${1/*=/}"               # unfiltered log file or null
       ;;
       priority=*) priority="${1/*=/}"       # priority level for output usually NOTICE
       ;;
       esac
       shift
    done
    [ -n "${DEBUG}" ] && filter=cat
    if ! type -t ${filter} &>/dev/null
    then filter=cat
    fi                                       # make sure filter function exists
    # priority level -> priority
    if [ -z "${LEVEL[${priority:-undef}]}" ]
    then  channel=/dev/null ; filter=cat ; output=/dev/null
    elif (( ${LEVEL[${priority}]:-10} < ${LEVEL[${MSG^^}]:-4} )) # publishing / versability level
    then log=/dev/null ; filter=cat
    fi
    [ "$log" != /dev/null ] && [ -d "${TMP_DIR}" ] && log="$TMP_DIR/$log"
    tee -a "$log" | $filter >"$channel"
    return $?
}

# more container info:
# https://docs.docker.com/engine/network/
# https://www.avonture.be/blog/docker-network-and-extra-hosts/

# interact with user for a selection from options (args), resturn option (string) selected.
# example: SELECTED=$(SELECT::item one two three four)
function SELECT::item() {
    local P=${1} ; shift ; local I REPLY ITEMS=($@)
    [ $# -le 1 ] && ( [ $# -gt 0 ] && echo "$1" && return 0 || return 1) # one selection or none
    [ -z "$(tty)" ] && echo "$1" && return 0  # no terminal control, return first item
    PS3="${Bold}${Black}To select one, type the number. Type <cntrl>d for none:${Reset} "
    MESSAGE WARN "Found ${#ITEMS[@]} hosts servicing on ${P/1883/MQTT}."
    tput bold ; tput setaf 4 ; select I in $@ # election table in blue and bold
    do
       echo -n ${Cuu1}${El} 1>&2
       case $REPLY in
       [1-9]*)
           if (( $REPLY <= ${#ITEMS[@]} ))
           then break
           else MESSAGE WARN  "Invalid selection number. If none type <cntrl>d"
           fi
       ;;
       esac
    done
    [ -z "$I" ] && return 1
    echo "$I"
}

# Will install nmap which may be not longer needed after the script
# Command takes about 20 seconds.
# example: HOSTS=$(SEARCH::service $PORT)   # no args: check for an active port service
function SEARCH::service() {
    local PORT=${1:-1883} NET=${2} HOST HOSTS MyNAME=$(hostname)
    if ! which nmap &>/dev/null             # routine depends on nmap
    then
        if ! ${SUDO:-sudo} apt install -y -qq nmap &>/dev/null
        then
            MESSAGE WARN "nmap Installation failed. Port service search failed."
            echo "localhost.internal"
            return 1
        fi
        MESSAGE INFO "Installed OS system function nmap."
        LOGGER NOTICE "Added OS network command nmap to the system."
    fi
    if [ -z "$2" ]
    then                                    # use gateway IP V4 network for scanning
        NET=$(route -4 -n | awk '/^0.0.0.0/{ print $2 ; }')
        [ -n "$NET" ] && NET="${NET}-254"
    fi
    # exclude this host by name as the name may change in time
    # include localhost                     # ToDo: check also IP V6
    MESSAGE NOTICE "Search local netwerk $NET for host(s) servicing on port ${PORT/1883/MQTT}."
    local PRT
    for PRT in ${SERVICES[mqtt,PORT]:-1883}
    do
        HOSTS+=$(nmap -pT:${PRT/MQTT/1883} -oG - --open --noninteractive ${NET} localhost | \
              awk '/[1-9][0-9]*.open.tcp./{
                   gsub("[()]","",$3); # gsub("\\..*","",$3);
                   printf("%s\n", $3); }' | \
              grep -v "^${MyNAME/.*/}")      # exclude this host hostname[.domain]
    done
    if [ -z "$(tty)" ]
    then                                     # automatic modus script, no interaction
        ! echo  "$HOSTS" | grep -q "localhost" && return 1
        echo localhost ; return 0
    fi
    local ALIAS SELECT=" " LOCAL=''
    for HOST in ${HOSTS}                     # check host container connectability
    do
        ALIAS=''
        # get host alias for container
        if DOCKER::Port ${PORT/MQTT/1883} ALIAS $HOST
        then                                 # add if new host found
            [ -z "${SELECT/* ${ALIAS} */}" ] && continue
            if [ "${ALIAS/*localhost*/localhost}" = localhost ]
            then
                SELECT=" localhost ${SELECT/# /}" # localhost is first on selection
            else
                SELECT="${SELECT/% /} ${ALIAS} "
            fi
        fi
    done
    if (( $(wc -w <<<"$SELECT" ) > 1 ))
    then                                     # interact to get a likely one
        SELECT=$(SELECT::item "${PORT}" ${SELECT})
    fi
    [ -z "${SELECT}" ] && \
       MESSAGE WARN "No host with service on port ${PORT} found!" && \
       return 1
    [ -z "${SELECT/*localhost*/}" ] && \
       MESSAGE INFO "Add docker run option: --add-host=${SELECT}:host-gateway"
    MESSAGE NOTICE "Use configuration for ${PORT/1883/MQTT} service: host ${SELECT/localhost/localhost.internal} and port ${PORT/MQTT/1883}." 
    echo "${SELECT}"
}

# check if port of a host can be connected to and is in listening modus
# from docker container e.g. mosquitto service running on the (same) host.
# returns (changed) host name to be used by a container.
# For localhost use localhost.internal add: --add-host host.docker.internal:host-gateway
# Use localhost as name for this host
# Function usage: DOCKER::Port $PORT NAME $HOST       # scan host for active port PORT
function DOCKER::Port() {
    local port=${1:-1883} hostvar=${2:-name} ; shift ; shift
    local name
    printf -v $hostvar "%s" ""                        # clear variable
    #function Internal() {                            # depricated
    #   local AddHost=""
    #   #! which docker &>/dev/null && return 0       # docker not installed yet
    #   [ -z "${1/%*.internal/}" ] && AddHost="--add-host=${1/.internal/.internal:host-gateway}"
    #   # side effect: installs docker image 'alpine'
    #   ${SUDO}docker run -i --rm $AddHost alpine nc -w 10 -z $1 $port &>/dev/null
    #   return $?
    #}
    # search and check port of DNS host external to docker is in listening modus
    local MyNAME=$(hostname) ; MyName=${MYName/.*/}
    for name in $@ localhost ${MyNAME}                # localhost has priority on hostname
    do
       name=${name/.*/}                               # allow only local host names
       [ "$name" = "${MyNAME/.*/}" ] && name=localhost  # alias host name for this host
       if nc -w 10 -z $name $port &>/dev/null         # -z: do not exchange data
       then break
       else name=""
       fi
    done
    [ -z "$name" ] && return 1
    printf -v $hostvar "%s" $name
    return 0
}

# check if system needs to be updated. Update if last update was older as a week ago
APT_UPGRADE_CNT=                             # nr of upgradable packages. Dlft: undefined
function APT::UPGRADABLE() {
   local CNT="$APT_UPGRADE_CNT" fake=${1:-fake}
   [ -z "${APT_UPGRADE_CNT}" ] && MESSAGE STATE "Checking OS system for updates"
   [ -n "${2}" ] && APT_UPGRADE_CNT=""       # reset count
   if [ -z "$APT_UPGRADE_CNT" ]
   then
       [ -n "${2}" ] && MESSAGE INFO "Checking OS system for remaining updates"
       if ! sudo true || ! sudo --validate 
       then
            MESSAGE WARNING "Superuser credentials are required to get upgrade info. Skip upgrading."
            printf -v ${fake} "%s" "0:0:0:0" && APT_UPGRADE_CNT="0:0:0:0"
            return 1
       fi
       BAR::START "OS updates?" 15
       # check if there are upgradeable packages
       LANGUAGE=en ${SUDU:-sudo} apt update -q 2>/dev/null  | \
               sed -e 's/^\r//' -e 's/\r$//' -e 's/\r/\n/g' | \
               APT::show log=updates priority=NOTICE filter="APT::filter"
       BAR::STOP
       echo -n "OS packages: " >${TMP_DIR}/upgrades
       CNT=$(LANGUAGE=en apt-get full-upgrade --yes --no-act --quiet 2>/dev/null | \
               grep 'upgraded, ' | tee -a ${TMP_DIR}/upgrades | \
               sed -e 's/[0-9][0-9]*/:&/g' -e 's/[^0-9:]//g' -e 's/^://' -e '/^ *$/d' | \
               grep -P '^([0-9])+(:([0-9])+){3}$' )  # nr upgraded:nr installed:nr autoremoved:nr kept
       [ -z "${CNT}" ] && CNT=0:0:0:0        # count failed
       (( "${CNT/:*/}" > 0 )) && [ -s ${TMP_DIR}/upgrades ] && [ -z "${INSTALLED[upgrade]}" ] && \
           INSTALLED[upgrade]="$(cat ${TMP_DIR}/upgrades ) " # only once
       (( "${CNT/*:/}" > 0 )) && INSTALLED[kept]="OS system packages kept back: ${CNT/*:/}."
       rm -f ${TMP_DIR}/upgrades
   fi
   printf -v ${fake} "%s" ${CNT} ; APT_UPGRADE_CNT="${CNT}"
   (( ${CNT/:*/} == 0 )) && return 1
   return 0
}

GAWK=gawk                                    # need gawk iso awk in logging filter
# upgrade the OS system CLI language: gb_GB.UTF-8
function UPDATE_SYSTEM() {
   declare -i RTS=0 CNT=0
   if [ "$GAWK" = gawk ] && ! which gawk >/dev/null  # check only once, if no gawk try to install it
   then
        LOGGER NOTICE "Try to install gawk application."
        if ! ${SUDO:-sudo} apt install --yes -qq gawk &>/dev/null
        then
            MESSAGE WARN "Unable to install gawk needed by APT::show."
            GAWK=cat
        else
            LOGGER NOTICE "Installed gawk application"
        fi
   fi

   #
   # full-upgrade: basic plus hold packages incl removal
   function UPGRADE() {                      # arg1: type (upgrade or full-upgrade
       # returns 1 on failure                # arg2: nr onhold
       local type ans=no nr=0:0:0:0
       declare -i onhold=0 mysecs=0          # timing=0
       type=${1,,} ; sudo true               # sudo cache update

       # nr: #upgraded:#installed:#removable:#kept back
       case ${1,,} in
       full-upgrade)
           APT::UPGRADABLE nr reset >/dev/null ; mysecs=$(( (${nr/:*/}*7)*155/100 ))
           ;;
       upgrade)
           APT::UPGRADABLE nr ; mysecs=$(( (${nr/:*/})*220/100 ))
           ;;
       autoremove)
           APT::UPGRADABLE nr
           mysecs=${nr/#[+(0-9)]:[+(0-9)]:/} ; mysecs=$(( (${mysecs/:*/})*115/100 ))
           ;;
       *) return 1                           # type not supported
           ;;
       esac
       printf -v "${2:-fake}" "%s" $nr
       (( ${mysecs} <= 0 )) && MESSAGE NOTICE "OS system is up to date." && return 0 # up to date

       MESSAGE NOTICE "Trying to ${type/full-/fully } ${nr/:*/} OS system packages."
       local tuned
       BAR::secs $mysecs tuned
       MESSAGE NOTICE "OS updates takes about $(( $tuned/60 + 1 )) minutes."

       if (( ($tuned/60) > 10 ))             # more as 10 minutes, skip upgrading
       then
               MESSAGE WARNING "Skipping OS updates. Limit is 10 minutes (expect timing is $(($tuned/60))."
               MESSAGE NOTICE "Try manual OS update 'sudo apt update ; sudo apt ${type,,}'."
               APT_UPGRADE_CNT="0:0:0:${nr/:*/}" ; printf -v ${2:-fake} "%s" "$APT_UPGRADE_CNT"
               return 0
       elif TTY && [ "${type/*upgrade/upgrade}" = upgrade ]
       then
           read -p "Hit ${Blue}enter key${Reset} within 10 seconds to ${Blue}${Under}skip the OS ${type^^}${Reset}." -t "${T:-10}" ans
           (( $? > 0 )) && ans=no && echo >$VERBOSE
           echo -e -n "${Cuu1}${El}" >$VERBOSE
       else ans=no
       fi
       if [ "$ans" != no ] ; then unset INSTALLED[upgrade] ; return 0 ; fi   # do no take action

       case "${type}" in
         upgrade|full-upgrade)
           BAR::START "OS ${type^^}:" ${mysecs}
           LANGUAGE=en ${SUDO:-sudo} apt-get --yes --quiet ${type,,} 2>/dev/null | \
               sed -e 's/^\r//' -e 's/\r$//' -e 's/\r/\n/g' | \
               APT::show log=OSupgrade priority=NOTICE filter="APT::filter"
         ;;
         autoremove)
           BAR::START "OS ${type^^}:" ${mysecs}
           LANGUAGE=en ${SUDO:-sudo} apt autoremove --yes --quiet 2>/dev/null | \
               APT::show log=OSupgrade priority=NOTICE filter="APT::filter"
         ;;
       esac
       (( $? > 0 )) && rts=1                 # errors
       BAR::STOP # timing
       (( rts == 1 )) && ERRORS OSupgrade && return 1
       #(( ${timing:-0} > $mysecs )) && \
       #    MESSAGE INFO "Increase OS system upgrading algorithm."

       APT::UPGRADABLE nr reset >/dev/null
       printf -v "${2:-fake}" "%s" ${nr/*:/} # upgraded:installed:remove:kept back
       return ${nr/:*/}
   }

   local todo rts=0 notice="OS system packages are up to date."
   if ! APT::UPGRADABLE todo
   then
       MESSAGE INFO "No OS packages to be updated."
       return 0                              # if nothing to upgrade return
   fi
   MESSAGE STATE "Upgrading ${todo/:*} OS system packages"
   # try a basic OS packages update
   if UPGRADE upgrade todo                   # upgrade basic packages
   then
       if (( ${todo/*:/} > 0 ))              # pkgs kept back
       then
           notice="OS system packages: ${todo/:*/} updated, $(echo ${todo} | cut -d ':' -f 2) installed. ${todo/*:/} packages are kept back."
           if UPGRADE full-upgrade todo
           then
               notices="OS system package ${todo/:*/} updated, $(echo ${todo} | cut -d ':' -f 2) installed. ${todo/*:/} packages are kept back."
           else
               rts=1
           fi
       fi

       local kept=$(echo "${todo}" | cut -d ':' -f 3 )   # any package to be removed
       if (( "${kept:-0}" > 0 ))
       then
           if UPGRADE autoremove
           then notices+=" Removed ${kept} packages." 
           else rts=1 ; fi                   # autoremove command failed
       fi

   else
       rts=1                                 # upgrade command failed
   fi
   if (( ${rts} != 0 ))
   then
       notices="OS system packages upgrade is not completed."
       # ERRORS OSupgrade && MESSAGE SKIPPED ${notices:-Upgrade not completed}
   fi
   if [ -n "$notices" ]
   then
        MESSAGE NOTICE "${notices}" ; LOGGER NOTICE "${notices}"
   fi
   rm -f ${TMP_DIR}/OSupgrade                # clean up update logging
   APT_UPGRADE_CNT=${todo}                       # update global update state var
   return 0                                  # next time, try again
}

# #######################################################################
# ******************* services and docker containter definitions ********
# For some info on docker configuration and commands: see e.g. https://linuxconfig.org/?s=docker

# ***************** docker containers ***********************************
# default volume options timezone and docker.sock
DEFAULT_OPTIONS="
    --volume=/etc/localtime:/etc/localtime:ro
    --volume=/var/run/docker.sock:/var/run/docker.sock"
# container installation definitions should be in a sort of library database
declare -A DOCKERS                  # array with container installation details
# check integrety of download container images
export DOCKER_CONTENT_TRUST=1

MQTT_HOST="${MQTT_HOST}"             # dflt MQTT (external) service (localhost)  host to be used.
# next creates a single point of crential picking
USER_CRED="${USER_CRED}"            # flt user:password credentials. Single one for all?
# ************************** HOMEASSTANT ********************************
# see also: https://www.homeautomationguy.io/blog/home-assistant-tips/installing-docker-home-assistant-and-portainer-on-ubuntu-linux
# container HOMEASSISTANT WEBgui on port 8123
# service description
DOCKERS[homeassistant]="Home Assistant Systsem (HAS). WebGui on port 8123"
# container minimal disk space MB initial + operational space
DOCKERS[homeassistant,MEM]=3200+1000
DOCKERS[homeassistant,TIME]=400                  # measured pull seconds
# docker container data (home) directory base
DOCKERS[homeassistant,HOME]=${DOCKERDIR}/homeassistant
# container image in repository docker
DOCKERS[homeassistant,IMAGE]=ghcr.io/home-assistant/home-assistant:stable
# container name
DOCKERS[homeassistant,NAME]=homeassistant        # should be unique or first 12 chars image ID
# docker run default options
DOCKERS[homeassistant,DFLT]=${DEFAULT_OPTIONS}
# run with user id with private data
DOCKERS[homeassistant,USER]=homeassistant
# run with WebGUI on port
DOCKERS[homeassistant,PORT]='--publish=8123:8123' # WEBgui via http://localhost:8123
# install volumes in home dir of the container
DOCKERS[homeassistant,DATA]=/config
# containers needs more own arguments, maybe empty
# dbus is needed for BlueTooth access
DOCKERS[homeassistant,OPTIONS]="
    --volume=/run/dbus:/run/dbus:ro
    --device-cgroup-rule='c!188:*!rw'"            # !-char will be converted to spece
#    --workdir=/config
#    --privileged                                 # will run as root
#    --network=host                               # gives container access to host docker network
# timezone this house is situated
DOCKERS[homeassistant,ENV]="
    --env=TZ=Europe/Amsterdam
"
DOCKERS[homeassistant,CMD]=                       # command to be run at start
DOCKERS[homeassistant,DEP]=mqtt                   # HAS needs MQTT support (mosquitto or mqtt5)
DOCKERS[homeassistant,PREP]="Preparation: Default homeassistant runs as user '${Black}${DOCKERS[homeassistant,USER]}${Reset}'.
"
#DOCKERS[homeassistant,CUSTOM]="HACS"             # add HACS custom packages (deprecated)
DOCKERS[homeassistant,CUSTOM]=""                  # from 2026.11 is build in as Marketplace
DOCKERS[homeassistant,AFTER]="
The docker container homeassistant will automatically start.
Login via http://${HOSTIP}:8123  to allow HAS to start search for devices and install integrations.
${Red}Remark${Reset}: exported port e.g. 8123 can make the HAS service remote accessable.
Homeassistant will add the custom: ${DOCKERS[homeassistant,CUSTOM]// /, /}.

Default homeassistant will try to identify an MQTT service. Preferred is to use the local internal host: localhost.internal .
"
# default args: --name, --restart, --env TZ, --user, --publish, --volume /var/run/docker.sock

# ************************* ZIGBEE@MQTT *********************************
# ZIGBEE2MQTT docs: https://zigbee2mqtt.io/guide/installation and /configuration
# used: https://www.zigbee2mqtt.io/guide/installation/02_docker.html#running-the-container
# container ZIGBEE2MQTT (handle zigbee devices WEBgui on port 8080)
DOCKERS[zigbee2mqtt]="Zigbee to MQTT gateway service. WebGui on port 8080."
# container minimal disk space MB initial + operational space
DOCKERS[zigbee2mqtt,MEM]=200+100
DOCKERS[zigbee2mqtt,TIME]=35              # measured pull time seconds
# docker container data (home) directory base
DOCKERS[zigbee2mqtt,HOME]=${DOCKERDIR}/zigbee2mqtt
DOCKERS[zigbee2mqtt,IMAGE]=ghcr.io/koenkk/zigbee2mqtt
DOCKERS[zigbee2mqtt,NAME]=zigbee2mqtt
DOCKERS[zigbee2mqtt,USER]=zigbee2mqtt     # runs as zigbee2mqtt user
DOCKERS[zigbee2mqtt,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[zigbee2mqtt,PORT]='--publish=8080:8080'   # WEBgui via http://localhost:8080
# see: https://zigbee2mqtt.io/guide/adapters/ e.g. /ember2net.html
ZIGBEE_DONGLES="(Nabu_Casa|HubZ_Smart|Sonoff_Zigbee)" # defined dongles add more
# device will be detected automatically, group access is added to container
DOCKERS[zigbee2mqtt,DEVICE]=""            # /dev/serial/by-id/usb-ZIGBEE-DONGLE-serial-if00
DOCKERS[zigbee2mqtt,DATA]=/app/data:rw    # where configuration.yaml resides
# CHANGE NEXT -- device  LINE !!!!!
# zigbee dongle: the device needs to be found via ls -l /dev/serial/by-id/ command!!!
DOCKERS[zigbee2mqtt,OPTIONS]="
   --volume=/run/udev:/run/udev:ro"
DOCKERS[zigbee2mqtt,ENV]="
    --env=TZ=Europe/Amsterdam
"
# zig2mqtt configuration.yaml to be updated with zigbee dongle, frontend, etc.
# container will startup hopefully without initial 'onboarding webGUI'.

# Some help to identify dongle:
#   lsusb: Shenzhen Riite (Sonoff with extra HAS firmware installed (/dev/ttyUSB0)
#  --device=
#   /dev/serial/by-id/usb-Itead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_V2_<your serial>-if00-port0:/dev/ttyACM0)"
# config serial:
#   port: /dev/serial/by-id/usb-Itead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_V2_<your serial>-if00-port0
#   adapter: ember
#   baudrate: 115200
#   rtscts: false

#   lsusb: Nabu Casa ZBT-2 (/dev/ttyACM0): 
#  --device=
#   /dev/serial/by-id/usb-Silicon_Labs_HubZ_Smart_Home_Controller-(your serial #)-if01-port0:/dev/ttyACM0
#   /dev/serial/by-id/usb-Nabu_Casa_ZBT-2_(your serial #)-if00:/dev/ttyACM0)
# see: https://community.home-assistant.io/t/zigbee2mqtt-zbt-2/955316/2
# config serial:
#   port: /dev/serial/by-id/usb-Nabu_Casa_ZBT-2_(your serial #)-if00
#   adapter: ember
#   baudrate: 460800
#   rtscts: true

# for access ERRORS resolution with ownership inside container, add e.g.
# --user=1001:1001 and gid dialout: --add-group=20
# docker run -it --entrypoint /bin/sh --device /dev/ttyACM0 koenkk/zigbee2mqtt -c "ls -halt /dev/ttyACM0"
# and/or run without detach and restart option
# add dialout:20:1 to /etc/subgid
# HUGE mention has to go to schklom: https://github.com/moby/moby/issues/43019#issuecomment-1062199525
# see also: https://stackoverflow.com/questions/76683335/passing-a-device-to-a-container-running-on-rootless-docker

# if needed command arguments
DOCKERS[zigbee2mqtt,CMD]=
DOCKERS[zigbee2mqtt,DEP]=mqtt       # container depends on service mosquitto to run
DOCKERS[zigbee2mqtt,PREP]="Preparation: Default zigbee2mqtt runs as user '${Black}${DOCKERS[zigbee2mqtt,USER]}${Reset}'.
Make sure you identify where the Zigbee dongle is available. E.g. ls /dev/serial/by-id/ or change that in the configuration.
"
DOCKERS[zigbee2mqtt,AFTER]="
The docker container zigbee2mqtt will automatically start.
Use http://$(HOSTIP):8080 to define dongle Z2M configuration, log level and web frontend first.

If connected to dongle, the antenna led will stop flashing.
Then reload via http://$(HOSTIP):8080  to allow zigbee devices to join.

${Red}Security remark${Reset}:
  The exported port ${Black}8080${Reset} can make the zigbee service remote accessable.
  See: https://www.zigbee2mqtt.io/guide/configuration/

Serial dongle Z2M configuration how-to:
  Use 'ls /dev/serial/by-id/' to obtain device path and name
    ${Italic}port${Reset}: e.g. ${Black}/dev/serial/by-id/usb-Nabu_Casa_ZBT-2_(your serial #)-if00${Reset}
    ${Italic}adapter${Reset}:  ${Black}ember${Reset}
    ${Italic}baudrate${Reset}: ${Black}460800${Reset} for Nabu Casa,
              ${Black}115200${Reset} for Sonoff zigbee dongle
    ${Italic}rtscts${Reset}:   ${Black}true${Reset}   for Nabu Casa,
              ${Black}false${Reset}  for Sonoff dongle

Default zigbee2mqtt will try to identify an ${Black}MQTT${Reset} (default port 1883) service.
Preferred is to use the local internal host: ${Black}${Italic}localhost.internal${Reset}.
Change zigbee2mqtt configuration settings to use non default credentials for MQTT service.
"


# default args: --name, --restart, --env TZ, --user, --publish, --volume /var/run/docker.sock

# alternative to wud and maybe portainer: dockercheck
# see https://github.com/mag37/dockercheck download bash script, check options to use, crontab
# download:
# curl -L https://raw.githubusercontent.com/mag37/dockcheck/main/dockcheck.sh -o ~/dockcheck.sh
# or with wget -O ~/dockcheck.sh "https://raw.githubusercontent.com/mag37/dockcheck/...
# chmod +x ~/dockcheck.sh

# ************************* WUD *****************************************
# container WUD (containers automatic update service. WEBgui on 3000 port.)
DOCKERS[wud]="Watch's Update Docker service. WebGui on port 3000."
# container minimal disk space MB initial + operational space
DOCKERS[wud,MEM]=250+25
DOCKERS[wud,TIME]=85                      # measured pull time seconds
# docker container data (home) directory base
DOCKERS[wud,HOME]=${DOCKERDIR}/wud
DOCKERS[wud,IMAGE]=getwud/wud
DOCKERS[wud,NAME]=wud
DOCKERS[wud,USER]=""
DOCKERS[wud,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[wud,PORT]='--publish=3000:3000'   # WEB gui as e.g. http://localhost:3000
DOCKERS[wud,DATA]=/store
# remove WUD_TRIGGER_DOCKER_LOCAL_PRUNE line for only get notices
# read WUD documenation for triggers for needs of other trigger actions as eg email
# do not use spaces in LOCAL_CRON env definition
# WUD CRON: check for updates weekly
# notify via email. Add next lines without comment char to OPTIONS list (not yet tested)
#    --env=WUD_TRIGGER_SMTP_LOCAL_HOST=smtp_server
#    --env=WUD_TRIGGER_SMTP_LOCAL_PORT=465  
#    --env=WUD_TRIGGER_SMTP_LOCAL_FROM_ADDRESS=this_host_address
#    --env=WUD_TRIGGER_SMTP_LOCAL_TO=recipient_email_address
# next 3 not required. For GMAIL one need to have a dedicated account for this
#    --env=WUD_TRIGGER_SMTP_LOCAL_USER=unknown
#    --env=WUD_TRIGGER_SMTP_LOCAL_PASS=abacadabra
#    --env=WUD_WATCHER_LOCAL_CRON=@weekly
#    !-char will be converted to space
DOCKERS[wud,ENV]="
    --env=TZ=Europe/Amsterdam
    --env=WUD_WATCHER_LOCAL_CRON='15!1!*!*!6'
    --env=WUD_TRIGGER_DOCKER_LOCAL_PRUNE=true"
# authentication is required from v9.8.0+ Dflt: use USER_CRED credentials
DOCKERS[wud,ENV]+="
    --env=WUD_AUTH_ADMIN_USER=$( if [ -z "${USER_CRED}" ] ; then echo admin ; else echo ${USER_CRED/:*/} ; fi )
    --env=WUD_AUTH_ADMIN_PASSWORD=$( if [ -z "${USER_CRED}" ] ; then echo adminMYpassword ; else echo ${USER_CRED/*:/} ; fi )"
DOCKERS[wud,CMD]=""
DOCKERS[wud,PREP]="Preparation: Default wud runs as user '${Black}${DOCKERS[wud,USER]:-anonymous}${Reset}'.
"
DOCKERS[wud,AFTER]="
A less simpler and more powerfull alternative is to install Portainer.
The docker container wud (What's up Docker) will automatically start.
Login via http://$(HOSTIP):3000.
${Red}Security remark: exported port 3000 can make wud remote accessable.
See: https://getwud.github.io/wud/#/
Using environment settings: ${DOCKERS[wud,ENV]}
Web admin credentials: '${USER_CRED:-admin:adminMYpassword}'. See ./wud/setup.sh.
"
# default args: --name, --restart, --env TZ, --user, --publish, --volume /var/run/docker.sock

# ************************ GO2RTC ****************************************
# container GO2RTC (container video streaming service WEBgui on port 1984)
# See: https://github.com/AlexxIT/go2rtc
DOCKERS[go2rtc]="Video streaming service. WebGui on port 1984."
# container minimal disk space MB initial + operational space
DOCKERS[go2rtc,MEM]=260+2
DOCKERS[go2rtc,TIME]=45                    # measured pull time seconds
# docker container data (home) directory base
DOCKERS[go2rtc,HOME]=${DOCKERDIR}/go2rtc
DOCKERS[go2rtc,IMAGE]=alexxit/go2rtc
DOCKERS[go2rtc,NAME]=go2rtc
DOCKERS[go2rtc,USER]=go2rtc                # security?
DOCKERS[go2rtc,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[go2rtc,PORT]='--publish=1984:1984' # WEB gui via http://localhost:1284
DOCKERS[go2rtc,DATA]=/config
DOCKERS[go2rtc,OPTIONS]=""
#    --privileged
#    --network=host"
DOCKERS[go2rtc,ENV]="
    --env=TZ=Europe/Amsterdam
"
DOCKERS[go2rtc,CMD]=
DOCKERS[go2rtc,PREP]="Preparation: Default go2rtc runs as user '${Black}${DOCKERS[go2rtc,USER]:-anonymous}${Reset}'.
"
DOCKERS[go2rtc,AFTER]="
The docker container go2rtc (the ultimate camera stream application) will automatically start.
See: https://docs.frigate.video/guides/configuring_go2rtc/
Or github pages: https://github.com/AlexxIT/go2rtc
${Red}Security remark: exported port 3000 can make go2rtc remote accessable.${Reset}
"
# default args: --name, --restart, --env TZ, --user, --publish, --volume /var/run/docker.sock

# *********************** MATTER ****************************************
# From: https://github.com/matter-js/python-matter-server/blob/main/docs/docker.md
# container MATTER (containers update server)
DOCKERS[matter]="Generalized device managing service for matter devices. Preferrable via Thread."
# container minimal disk space MB initial + operational space
DOCKERS[matter,MEM]=400+10
DOCKERS[matter,TIME]=27
# docker container data (home) directory base
DOCKERS[matter,HOME]=${DOCKERDIR}/matter
#DOCKERS[matter,IMAGE]=ghcr.io/home-assistant-libs/python-matter-server:stable
DOCKERS[matter,IMAGE]=ghcr.io/matter-js/python-matter-server:stable
DOCKERS[matter,NAME]=matter
DOCKERS[matter,USER]=""                   # security?
DOCKERS[matter,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[matter,PORT]=""
DOCKERS[matter,DATA]=/data
DOCKERS[matter,OPTIONS]="
    --network=host
    --security-opt=apparmor=unconfined"
DOCKERS[matter,ENV]="
    --env=TZ=Europe/Amsterdam
"
# WITH BLUETOOTH LOCAL COMMISIONING add cmd args after image:
#      --storage-path /data --paa-root-cert-dir /data/credentials --bluetooth-adapter 0
DOCKERS[matter,CMD]=""
DOCKERS[matter,DEP]=homeassistant
DOCKERS[matter,PREP]="Preparation: Default matter runs as user '${Black}${DOCKERS[matter,USER]:-anonymous}${Reset}'.
"
DOCKERS[matter,AFTER]="
The docker container matter will automatically start and integrates with HAS.
See: https://www.home-assistant.io/integrations/matter/
"
# default args: --name, --restart, --env TZ, --user, --publish, --volume /var/run/docker.sock

# *********************** MQTT ****************************************
# this is not operational!!!
# thanks to: https://github.com/sukesh-ak/setup-mosquitto-with-docker
# container MQTT (containers update server) Alternative to mosquitto service
DOCKERS[mqtt5]="Mosquitto service (eclipse) for MQTT messages e.g. zigbee2mqtt, tasmota, etc. WebGui on port ${SERVICES[mosquitto,PORT]:-1883}. Not operational."
# container minimal disk space MB initial + operational space
DOCKERS[mqtt5,MEM]=400+10
# docker container data (home) directory base
DOCKERS[mqtt5,HOME]=${DOCKERDIR}/mqtt5
DOCKERS[mqtt5,IMAGE]=eclipse-mosquitto
DOCKERS[mqtt5,NAME]=mqtt5
DOCKERS[mqtt5,USER]=mosquitto
DOCKERS[mqtt5,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[mqtt5,PORT]="--publish=${SERVICES[mosquitto,PORT]:-1883}:1883"
DOCKERS[mqtt5,PORT]+="
    --publish=9001:9001"
DOCKERS[mqtt5,DATA]="
    /data
    /config
    ${DOCKERS[mqtt5,HOME]}/log"
DOCKERS[mqtt5,OPTIONS]="
    --network=host"
DOCKERS[mqtt5,CMD]=""
DOCKERS[mqtt5,PREP]="Preparation: Default mqtt5 runs as user '${Black}${DOCKERS[mqtt5,USER]:-anonymous}${reset}'.
"
DOCKERS[mqtt5,AFTER]="
The docker container mqtt5 (MQTT service) will automatically start and integrates with HAS.
See: https://www.hivemq.com/blog/how-to-get-started-with-mqtt/
In case of docker containers on this host connecting to MQTT service:
se localhost.internal as MQTT service host when using bridge network.
"
# default args: --name, --restart, --env TZ, --user, --publish, --volume /var/run/docker.sock

# ************************* LyrionMusicServer ***************************
# container lyrionmusic server : plays music from central archive to lyrion players (RPi4+)
DOCKERS[lyrionmusic]="LyrionMusic Server for Lyrion Players. WebGui on port 9000."
# docker container data (home) directory base MB initial + operational space
DOCKERS[lyrionmusic,MEM]=180+500
DOCKERS[lyrionmusic,TIME]=12
# docker container data (home) directory base
DOCKERS[lyrionmusic,HOME]=${DOCKERDIR}/lyrionmusic
DOCKERS[lyrionmusic,IMAGE]='lmscommunity/lyrionmusicserver:stable'
DOCKERS[lyrionmusic,NAME]=lyrionmusic
DOCKERS[lyrionmusic,USER]=lyrionmusic
DOCKERS[lyrionmusic,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[lyrionmusic,PORT]="--publish=3483:3483/tcp"
DOCKERS[lyrionmusic,PORT]+="
    --publish=3483:3483/udp"
DOCKERS[lyrionmusic,PORT]+="
    --publish=9000:9000/tcp"
DOCKERS[lyrionmusic,PORT]+="
    --publish=9090:9090/tcp"
DOCKERS[lyrionmusic,DATA]=/conf
DOCKERS[lyrionmusic,OPTIONS]="
           --env=HTTP_PORT=9000
           --device=/dev/snd:/dev/snd:rwm
           --workdir=/config"
DOCKERS[lyrionmusic,ENV]="
    --env=TZ=Europe/Amsterdam"
DOCKERS[lyrionmusic,CMD]=""
DOCKERS[lyrionmusic,PREP]="Preparation: Default lyrionmusic runs as user '${black}${DOCKERS[lyrionmusic,USER]:-anonymous}${Reset}'.
"
DOCKERS[lyrionmusic,AFTER]="
The docker container lyrionmusic LMS (Lyrion Music Server) will automatically start and integrates with HAS.
Login via http://$(HOSTIP):9000
The server needs one or more LMS clients to listen to the music. E.g. via RPi running simple special image.
See: https://lyrion.org/
"

# ************************* Portainer ***************************
# see: https://pimylifeup.com/raspberry-pi-portainer/
# container portainer server : docker container GUI manager (create, edit, stop) on port 9443
DOCKERS[portainer]="Portainer docker container (create/edit/stop/start) manager. WubGui on port 9002."
# docker container data (home) directory base MB initial + operational space
DOCKERS[portainer,MEM]=170+25
DOCKERS[portainer,TIME]=11
# docker container data (home) directory base
DOCKERS[portainer,HOME]=${DOCKERDIR}/portainer
DOCKERS[portainer,IMAGE]='portainer/portainer-ce:latest'
DOCKERS[portainer,NAME]=portainer
DOCKERS[portainer,USER]=""
DOCKERS[portainer,DFLT]=${DEFAULT_OPTIONS}
DOCKERS[portainer,PORT]="--publish=8000:8000/tcp"
# https access:
#DOCKERS[portainer,PORT]+="
#    --publish=9443:9443/tcp"
# may need this for http access
DOCKERS[portainer,PORT]+="
     --publish=9002:9000/tcp"
DOCKERS[portainer,OPTIONS]="
     --env=HTTP_PORT=9002"
DOCKERS[portainer,DATA]=/data
DOCKERS[portainer,ENV]="
    --env=TZ=Europe/Amsterdam"
DOCKERS[portainer,CMD]=""
DOCKERS[portainer,PREP]="Preparation: Default portainer runs as user '${Black}${DOCKERS[portainer,USER]:-anonymous}${Reset}'.
"
DOCKERS[portainer,AFTER]="
The alternative is to install WUD (What's up Docker).
The docker container Portainer (docker containers manager) on port 9443 will automatically start.
${Red}To administer the first user login (immediately) via http://hostname:9002 or via https://hostname:9443.${Reset}
If not in time just restart portainer to put portainer in authorisation modus.

See: https://pimylifeup.com/raspberry-pi-portainer/
or https://cylab.be/blog/434/simplify-your-docker-management-with-portainer
or for integration to homeassistant:
https://www.homeautomationguy.io/blog/home-assistant-tips/installing-docker-home-assistant-and-portainer-on-ubuntu-linux
"

# ***************************** END CONTAINER RUN DEFS ******************

# ################# services configurations #############################
declare -A SERVICES
SERVICES[upgrade]="OS system check OS for updates and apply (full) upgrades"

# ***************** DOCKER *********************************************
SERVICES[docker]="Docker container install and management system service/deamon."
SERVICES[docker,APP]=https://get.docker.com  # use docker from docker.com
# or use docker from debian repro         fall back is default
#SERVICES[docker,APP]="docker-buildx-plugin docker-rootless-extras docker.io"
# DOCKER EXTRA packages
# python only needed if python docker API is used, not yet needed
# compose if compose is used, not yet needed
#ADDON="docker-ce docker-ce-cli containerd.io docker-compose-plugin docker-compose python3-docker"
SERVICES[docker,ADDON]=python3-docker  # install docker custom
SERVICES[docker,PORT]=                 # default via local sockets, no remote access for docker commands
# Docker Engine API port: 2375 (unencrypted, unauthenticated remote http access) docker commands
#                         see https://gist.github.com/styblope/dc55e0ad2a9848f2cc3307d4819d819f
#                         or 2376 (https access, needs TLS configuration!) unsupported yet

# use python script inspect.py to check docker run args with running containers
# DOCKER EXTRA packages
# python only needed if python docker API is used, not yet needed
# compose if compose is used, not yet needed
# how to get more inside of running docker containers:
# hint: see docker documentation for usefull commands as 'ps', 'ls', 'cp', 'exec', 'logs', etc.

# ***************** MQTT service ******************************************
# search for (remote) MQTT service(s) in local network
SERVICES[mqtt]="Search a (local)host servicing MQTT protocol. Maybe a remote host."
SERVICES[mqtt,HOST]=${MQTT_HOST:-localhost} # hostname for localhost or hostname
SERVICES[mqtt,CLIENT]=${USER_CRED}     # allowed user client: dflt: anonymous, or user[:password]
SERVICES[mqtt,PORT]="1883"             # remote port
SERVICES[mqtt,PREP]="MQTT credentials: either anonymous (dlft) or MQTT_USER:USER_PASSWORD.
Use environment var USER_CRED=MQTT_USER:USER_PASSWORD to enable credential check."
SERVICE[mqtt,AFTER]="Containers should use the MQTT host name ${Bold}localhost.internal${Reset}."
#
#                                      # local MOSQUITTO service
SERVICES[mosquitto]="Mosquitto system broker service for MQTT messages e.g. from zigbee2mqtt, tasmota, etc."
SERVICES[mosquitto,CONF]=/etc/mosquitto/conf.d/HAS.conf  # mqtt configuration file for HAS
# next will be used by optional/alternative MQTT docker container config as well
# HOST=${HOSTIP:-localhost}            # LAN host for MQTT service
# localhost gives docker containers acces DNS problems e.g. zigbee2mqtt
SERVICES[mosquitto,HOST]=${HOSTNAME}   # default host for MQTT service
SERVICES[mosquitto,PORT]="1883 8883"   # default service port 1883, if bridge client: 8883
SERVICES[mosquitto,BRIDGE]=            # port in case mosquitto is acting as bridge: eg IP:8883
SERVICES[mosquitto,USER]=mosquitto     # default MQTT service system owner: user:password
SERVICES[mosquitto,PREP]="MQTT credentials: either anonymous (dlft) or MQTT_USER:USER_PASSWORD.
Use environment var USER_CRED=MQTT_USER:USER_PASSWORD to enable credential check."
SERVICES[mosquitto,CLIENT]=${USER_CRED} # allowed user client: dflt: anonymous, or user[:password]
SERVICE[mosquitto,AFTER]="Containers should use the MQTT host name ${Bold}localhost.internal${Reset}."

# ***************** AUTOFS *********************************************
SERVICES[autofs]="Autofs service to access NAS server for archives and backups."
# /etc/auto.master add: /- /etc/autofs.SMB.shares --timeout 15 browse
# /etc/autofs.SMB.shares: ${BACKUP_DIR} -fstype=cifs,rw,credentials=/etc/autofs.SMB.credentials,dir_mode=0750,file_mode=0640 :$NAS_SMB
SERVICES[autofs,PREP]="Define SMB share server and share. E.g. use env var AUTOFS_SHARE=//smb_server/share, or via interaction if not defined."
SERVICES[autofs,SHARE]=${AUTOFS_SHARE}   # samba smb //host/archive_dir
# using samba smb conventional authorisation. Alternative is Kerberos.
# /etc/autofs.SMB.shares: ${BACKUP_DIR} -fstype=cifs,rw,username=${CRED/,*/},password=${CRED/*,/},dir_mode=0750,file_mode=0640 :$SMB
# /etc/auto.SMB.credentials: username=${NAS_CREDENTIALS/,*/}\npassword=${NAS_CREDENTIALS/*,/}\ndomain=optional
SERVICES[autofs,PREP]+="
Define SMB via enviromment var SMB_CLIENT=SMB_USER:SMB_PASSWORD to use non guest credentials.
Default: public access. Make sure smb server configuration e.g. /etc/samba/smb.conf is configured."
SERVICES[autofs,CLIENT]=${SMB_CLIENT}

# ***************************** END SERVICES CONFIG DEFS ***************

# #######################################################################
# **************************** script functions *************************
# ***********definition of functions used in this bash script ***********

# check if service on port arg1 is accessable (arg2: also from remote)
# arg1: port, optional arg2: host (dflt HOSTIP local IP number)
function LISTENING() {                     # port is accessable?
    local H=${2:-${HOSTIP}} ; declare -i RTS=0 CNT=0
    for PRT in $( echo ${1} | sort | uniq)
    do
        for (( CNT=0 ; CNT < 2; CNT++ ))
        do
          if netcat -w 10 -z $H ${1:-12345} 2>/dev/null ; then break ; fi
          sleep 10
        done
        if (( CNT >= 2 ))
        then
             MESSAGE INFO "Port $H:$PRT is not in use by some service."
             RTS+=1
        fi
        MESSAGE INFO "Some service is listening on port $H:$PRT."
    done
    return $RTS
}

# function to obtain docker cmd 'run' from existing container
# updated alternative for older docker_replay python script
# TO DO: use existing containers installation details and allow run with updated arguments
function DOCKER_rerun(){
    MESSAGE WARNING "Docker rerun script is not yet implemented."
    return 1
} 

# correct directory ownership
# arg1: directory to create, arg2: ownership
function SET_DIRECTORY() {
    if ! ${SUDO:-sudo} mkdir -p "$1" || ! ${SUDO:-sudo} chmod 775 "$1"
    then
        return 1
    fi
    if [ -n "$2" ] && ! ${SUDO:-sudo} chown -R "${2}:docker" "$1" ; then return 1; fi
    return $?
}

# check if docker container image needs own home directory and is known as user.
# this is optional. Arg: containter name. Attention: dialout handling for user as uid:dialout.
# arg1: user id, arg2: container name
function CREATE_USER(){
    local USERID=${1/:*/} GRP CNTR=$2
    if ! [ "${1/*:/}" = dialout ]
    then
        if [ -n "${1/*:/}" ] && ! grep -q "^${1/*:/}:" /etc/group
        then
            ${SUDO:-sudo} addgroup ${1/*:/}
        fi
        GRP="--ingroup ${1/*://}"
    fi
    if [ -n "${USERID}" ]
    then
        if ! grep -q "^${USERID}:" /etc/passwd 
        then
             if [ -z "${CNTR}" ]
             then
                  MESSAGE WARNING "Missing container name for new user '${1/:/ group }'."
                  return 1
             fi
             # add user with gid to system accounts, disabled login
             # add user will set subuid and set subgid in container name space
             ${SUDO:-sudo} mkdir -p "${DOCKERS[$CNTR,HOME]}"
             if ! ${SUDO:-sudo} adduser \
                          --disabled-password --disabled-login \
                          --stdoutmsglevel=warn \
                          --comment "Docker container ${CNTR} user" \
                          --no-create-home \
                          ${GRP} \
                          --stdoutmsglevel=err --logmsglevel info \
                          --home "${DOCKERS[$CNTR,HOME]}" \
                          "${USERID}"
             then
                  MESSAGE ERR "Unable to create user '${1/:/, group }'.\nSkip container '${CNTR}' installation."
                  return 1
             fi
             if ! SET_DIRECTORY "${DOCKERS[$CNTR,HOME]}" "${USERID}"
             then
                  MESSAGE ERR "Failed to set dir ownership ${DOCKERS[$CNTR,HOME]}."
                  return 1
             fi
             MESSAGE NOTICE "Installed user ${1/:/, group member of }."
             MESSAGE NOTICE "Home directory '${DOCKERS[$CNTR,HOME]}' for container '${CNTR}'."
        fi
        if [ "${DOCKERS[${CNTR},USER]/*:/}" = dialout ]
        then
            ${SUDO:-sudo} usermod -aG dialout "${DOCKERS[${CNTR},USER]/:*/}"
        fi
    fi
    return $?
}

# generate docker run container arguments (alternative is to use compose YML)
# generate docker run CLI optineal arguments. 
# use composerize function to convert options to compose.yaml file
# arg1 containername, optional arg2: generate options but do not add UID etc. 
function CMD_RUN_CNTR() {
    # ARG1=name container,
    # if present e.g. ARG2=INFO it's called from HELP (no system changes)
    local CNTR=$1 TYPE ID INFO=''
    INFO+="\n    Optional webGUI access of container '${Black}$CNTR${Reset}':"
    INFO+="\n    ${DOCKERS[$CNTR]}"
    local rts=0 ITEM D
    # Generates sorted list of docker run options
    for TYPE in LABEL NAME DFLT USER OPTIONS ENV DATA PORT DEVICE DEP
    do
        if echo "${DOCKERS[$CNTR,$TYPE]}" | grep -q UNDEFINED
        then
             MESSAGE ERR "Container '$CNTR' with type '$TYPE' needs UNDEFINED completed. Skipped."
             MESSAGE NOTICE "See: $(echo "${DOCKERS[$CNTR,$TYPE]}" | grep UNDEFINED)"
             rts=1
        fi

        case "$TYPE" in
        LABEL)
            INFO+="\nAdded labels to container: script $VERSION, creation date."
            echo "--label=localhost.script=${SCRIPT}_${VERSION}"
            echo "--label=localhost.created=$(date -Iminutes)"
        ;;
        DFLT)
            INFO+="\nDefault run arguments: ${DOCKERS[$CNTR,DFLT]}."
            for ITEM in ${DOCKERS[$CNTR,DFLT]}
            do
                echo "${ITEM//!/ }"
            done
        ;;
        DATA)
            for ITEM in ${DOCKERS[$CNTR,DATA]}
            do
                ITEM=${ITEM//!/ }
                D=${ITEM/:*/} ; D=${DOCKERS[${CNTR},HOME]}${D/\/*\//\/}
                echo "--volume=${D}:${ITEM}"
            done
        ;;
        DEVICE)
            if [ -z "${DOCKERS[$CNTR,DEVICE]}" ]
            then
                    DOCKERS[$CNTR,DEVICE]=$(GET_DONGLE $CNTR)
            fi
            for ITEM in ${DOCKERS[$CNTR,DEVICE]}    # should be something like --device=/dev/ttyUSB0:/dev/ACM0
            do
               ID=${ITEM/*=/}                       # get serial device of the dongle
               # next depends if script USER has permission for /dev/serial/by-id directory
               # this may require sudo
               ID=$(readlink -f "${ID/:*/}")        # get GUID of dongle for access rights
               # add to group which has access
               if ! [ -c "${ID}" ]
               then
                   INFO+="\nDevice ${ID} is not a character device!. Not added as device."
               else
                   INFO+="\nAdding device ${ITEM/*=/} for container."
                   echo "${ITEM}"                   # to do: add mapping to eg /dev/ttyUSB0
                   ID=$(ls -g $ID | awk '{ print $3;}') 
                   INFO+="\nAdding group ${ID} for access to device."
                   echo "--group-add=${ID}"
               fi
               if [  -z "$2" ]                      # add group kernel mapping
               then
                   if ! grep -q ${ID} /etc/subgid
                   then                      # this may need a system reboot to enable it
                       ID="${ID}:$(grep ${ID} /etc/group | cut -d: -f3):1"
                       (cat /etc/subgid; echo "${ID}") >${TMP_DIR}/subgid
                       ${SUDO:-sudo} cp ${TMP_DIR}/subgid /etc/subgid
                       rm -f ${TMP_DIR}/subgid
                   fi
               fi
               ID=
            done
        ;;
        PORT)
            for ITEM in ${DOCKERS[$CNTR,PORT]}
            do
                echo "${ITEM}"
            done
        ;;
        DEP)                                        # if needed add host access via internal network
            if echo ${DOCKERS[$CNTR,DEP]} | grep -q -P '(MQTT|mqtt|1883)' || \
               echo ${CONTAINERS} | grep -q -P '(mqtt5)'
            then
                # add 172.17.0.1 alias /etc/hosts of docker container
                if [ "${MQTT_HOST/*localhost*/localhost}" = localhost ]
                then
                   echo "--add-host=${MQTT_HOST/*localhost*/localhost}.internal:host-gateway"
                   INFO+="\nUse in container YAML config mqtt host '${MQTT_HOST/*localhost*/localhost}.internal' on port 1883"
                   LOGGER NOTICE "For container $CNTR: Use in YAML config mqtt host '${MQTT_HOST/*localhost*/localhost}.internal' on port 1883."
                   INSTALLED[$CNTR]+="\nUse in YAML config as mqtt host '${MQTT_HOST/*localhost*/localhost}.internal' on port 1883."
                fi
            fi
        ;;
        OPTIONS)
            INFO+="\n Added extra options: ${DOCKERS[$CNTR,OPTIONS]}"
            for ITEM in ${DOCKERS[$CNTR,OPTIONS]}
            do
                echo "${ITEM//!/ }"
            done
        ;;
        ENV)
            for ITEM in ${DOCKERS[$CNTR,ENV]}
            do
                if echo "$ITEM" | grep -q UNDEF
                then
                    INFO+="\nYou need to configure $ITEM!"
                else
                    echo "${ITEM//!/ }"
                fi
            done
        ;;
        NAME)
            # default name: first 12 chars of image id
            if [ -n "${DOCKERS[$CNTR,NAME]}" ]
            then
                 echo "--name=${DOCKERS[$CNTR,NAME]:-UNDEFINED}"
            fi
            INFO+="\nContainer name: '${DOCKERS[$CNTR,NAME]:-first 12 chars of image id}'"
        ;;
        USER)
            ID=${DOCKERS[$CNTR,USER]}  # do not create account. COMPOSE is run from HELP
            local U=${ID/:*/} G=${ID/*:/}
            if [ "$G" = dialout ]
            then                       # just for compatability previous version
                G=$(awk -F : '/^dialout:/{ printf("%d\n", $3);}' /etc/group)
                if !  grep -q 'dialout:' /etc/subgid
                then
                     if [ -z "$2" ]
                     then
                         ${SUDO:-sudo} sh -c "echo dialout:$G:1 >>/etc/subgid"
                         INFO+="\nAdded 'dialout' to gid namespace map /etc/subgid."
                     else
                         INFO+="\nWill add 'dialout' to gid namespace map /etc/subgid."
                     fi
                fi
            elif [ -n "$U" ] && grep -q "^$U:" /etc/passwd
            then
                G=$(id -g $U)
            fi
            if [ -n "${U}" ]
            then
                if [ -n "$2" ]        # called from HELP
                then
                    echo "--user=UID_of_${ID/:*/}:GID_of_${ID/*:/}"
                else
                    echo "--user=$(id -u ${U}):${G}"
                fi
                INFO+="\nRuns as user ${U} under group ${ID/*:/}."
            else
                INFO+="\nRuns with ${Purple}'anonymous'${Reset} permissions!"
            fi
        ;;
        *)
            MESSAGE ERR "Run args container '$CNTR' encountered unknown type '${Red}${TYPE}${Reset}'!"
            echo "${DOCKERS[$CNTR,$TYPE]}"
        ;;
        esac
    # next is a trick to get only one line if ran with /dev/null argument
    done | sort | uniq | sed '/^ *$/d'  >$TMP_DIR/args
    if [ -n "${DOCKERS[$CNTR,IMAGE]}" ]
    then
        INFO+="\nDocker container image:\t'${Black}${DOCKERS[$CNTR,IMAGE]}${Reset}'"
        echo "${DOCKERS[$CNTR,IMAGE]}" >>$TMP_DIR/args
    else
        MESSAGE ALERT "Configuration error. Missing container '$CNTR' image pull identifier."
        exit 1
    fi
    if [ -n "${DOCKERS[$CNTR,CMD]}" ]
    then
          INFO+="\n    Command and cmd arguments: ${Black}${DOCKERS[$CNTR,CMD]}${Reset}."
          for _ in ${DOCKERS[$CNTR,CMD]}
          do
              echo "$_" >>$TMP_DIR/args
          done
    fi
    INFO+="\n    See ${Black}${DOCKERS[$CNTR,HOME]}/data/log/datum.time${Reset} for logging info."
    MESSAGE INFO "${INFO}"
    # TMP_DIR/args has CLI 'docker run --detach' arguments
    awk '/^ *$/{ next ;} { print; }' $TMP_DIR/args # delete empty lines
    rm -f $TMP_DIR/args
    return $rts
}

# ##################################################################
# ################ HELP ############################################
# ##################################################################
# help dump/archive, restore container backups
function BACKUP_HELP() {
    VERBOSE=/dev/stdout
    echo -e "
To archive container data use: '$SCRIPT archive ${Italic}container_name${Reset} ...'.
To restore container data use: '$SCRIPT restore ${Italic}container_name${Reset} ...'.
Docker local container data will be stored in an unencrypted (!) compress datafile in the directory $BACKUP_DIR in the subdirectory container_name.
Dump files exceeding 3 tar-files and older as one month and will be removed.

Suggested is to store e.g. via autofs and SMB-archive on a remote (NAS) filesystem.
In this way the archive arrive automatically on a remote (NAS) filesystem.
Install autofs: 'sudo apt install autofs ; sudo systemsctl enable autofs'.
Autofs storage needs some security and testing work. And is not yet oprational.
Add file: '${Italic}echo \"${BACKUP_DIR} -fstype=cifs,rw,username=USER,password=USER_SECRET_PHRASE,dir_mode=0777,file_mode=0777 ://NAS_HOST/has_system\" | sudo tee /etc/auto.smb.shares${Reset}'.
Append smb share: '${Italic}echo \"/- /etc/auto.smb.shares --timeout 15 browse\" | sudo tee -a /etc/auto.master${Reset}'
and '${Italic}sudo systemctl restart autofs${Reset}'.
Add on NAS system in file /etc/samba/smb.conf:
'${Italic}
# autofs on /dev/smbXYZ
[has_system]
    path = /extra/HAS
    comment = containers homeassistant and zigbee2mqtt backup data
    read only = no
    browseable = no
    force create mode = 0660
    force directory mode = 2770
    valid users = @USER  # homeassistant?
    # guest ok = yes # is discouraged
    ${Reset}'
and restart smbd on the NAS.
Remember homeassistant has encrypted (tar) backups in home subdirectory 'backups'. Make sure to save the encryption key.
Optionally homeassistant will create unencrypted dumps.
Homeassistant new install will allow to restore the archived data on startup in the initial WebGui page.
"

}

# help information on stdout
function HELP(){
    local CNTRS=$(echo ${!DOCKERS[@]} | sed 's/,[A-Z][A-Z]*//g' | \
                awk '{ for(i=1;i<=NF;i++){print $i};}' | sort | uniq )
    local CNTR
    if [ -z "$1" ]
    then
        echo -e "
$SCRIPT script version: $VERSION

How to use this command:
   ${Black}[environment VAR=string] $0 [--level=LEVEL|--debug|--noprogress|help|default|install|update|upgrade|noupgrade|purge|${Italic}container|service ...]${Reset}

Environment options:
'${Black}MQTT_HOST=hostname${Reset}' external MQTT host service hostname.
    Default empty: script will scan local network or add localhost.internal.
'${Black}USER_CRED=user:passwoord${Reset}' Default: anonimous.

Argument options:
'${Black}--level=LEVEL${Reset}' or '${Black}-l=LEVEL${Reset}': level of verbosity.
    Levels of verbosity (prioritized): ${Black}$(echo ${!LEVEL[@]} | sed 's/ /, /g')${Reset}.
    Default logging level: $MSG
    Level DEBUG will disable term (coloring and progress bar) features and enable ALL level.
'${Black}--debug${Reset}': Script will show statements executed.
    Or use CLI environment variable 'DEBUG=on'.
    In debug mode the script will install containers with tty and attached.
    Tips:
       Coloring and progressbar will be disabled if termanal has no xterm capabilities.
       Use 'DEBUG=on bash $SCRIPT ....' to enable visibility of all script commands used.
       If available: terminal access to a running docker container: 'docker debug container_name'.
'${Black}--noprogress${Reset}: turn progress bar off.

'${Black}help${Reset}' gives this information as shown here.
'${Black}help${Reset} name1 ...' shows container docker 'docker run --detach ...'

'${Black}install${Reset}' installs or updates a docker container/image or system service (docker, mosquitto).
'${Black}upgrade|noupgrade|noupdate${Reset}' Upgrade of skip automtic upgrading the system OS applications.
'${Black}update${Reset}' update and restarts a docker container.
    Install or update may be followed with container name(s). Default: default set of containers.
'container' is either a container name (prefer lowercase) or defaults (all default containers).

The container will be created via the 'docker run args ... image' (detached/always start),
    where args are generated by the script.
    A copy can be found in container home directory: 'setup.sh'.
    Use enivironment variable DEBUG to run The script 'setup.sh' in attach mode. 
    On successful install an experimental compose.yaml file is generated in the container home directory.
If the docker container is dependent on a service the script will automatically install the service.

Local services host configuration:
Docker containers for which (manual) configuration
a local service is needed one should use ${Bold}localhost.internal${Reset} as host service name.
The localhost.internal should be added in the container compose file pointing to host-gateway in the docker internal network.
E.g. --add-host=localhost.internal:host-gateway
The script will try to detect such case and configure such e.g. for zigbee2mqtt and homeassistant containers.

Command arguments configuration examples:

${Blue}$SCRIPT defaults${Reset}
     Runs with default container/image and service set.
     Default containers or services are: ${DEFAULTS// /, }.

${Blue}$0${Reset} ${Red}delete ${Blue}${Italic}[container|service ...]${Reset}
${Blue}$0${Reset} ${Red}purge ${Blue}${Italic}[container|service ...]${Reset}
     Will stop, remove, delete container(s) and image(s).
     'purge' will not remove local stored data in home directory. 'delete' removes local data.
     If container name is 'docker' the docker app also will be removed from system.

${Blue}$0 help${Reset} ${Black}${Italic}container_name${Reset} ...
     Will show actions and help when installing '${Black}${Italic}name${Reset}'.
     Before installing containers or services first use 'help service/container ...'.

${Black}archive ${Italic}container_name ...${Reset} 
     Create a 'tar' dump of container data directory.
     Store the data in ${BACKUP_DIR} directory for an installed container.
     Use container_name '${Black}${Italic}all${Reset} for all installed containers.
     Amount of dump files is limited to 3. First in is removed.
     Default: make a archived dump of all installed container data.

     In case 'setup.sh' is available or 'help container' from script is ok,
     one can rm with docker CLI the container and use docker run or compose to start container.
     Hint: save the dumps on a separate filesystem! To do: encrypt the archive.

${Black}restore ${Italic}container_name ...${Reset} Restore a container from tar dump archive.
     Search and interact on available archived or user provided archive/config file
     for the docker container with container_name.
     Use container_name '${Black}${Italic}all${Reset} for all installed containers.
     Will pull latest image, unroll the data dump, and restart container.
     If setup-sh in archived dump is available use the the setup script. Setup script
     will prefer to start the container via compose.yaml file.

The script will only install a container image if there is enough free diskspace on the 'Linux' disk partition.
And warn if there is not enough free space when running the container in time.

${BLACK}Superuser rights${Reset}:
Some operations need super user 'root' permission (using --privileged as option).
If super user password is needed the script will ask via 'sudo' for the 'root' password.
Once the password is entered the script will reuse the provide root permission via 'sudo'.
Installing 'docker' the user '${Italic}$USER${Reset}' is added to the group to use docker commands.
To enable this one is advised to logout and login again.

The script will install automatically dependent system service(s) or containers when needed so.
If a docker image is already installed and running,
the script will try to  update the image and restart the container or service.
Note that if the docker container ${Italic}WUD${Reset} is installed,
one does not need to run this script for image version updates.

${Black}Advise${Reset}:
Before installing a docker container one is advised to obtain some preparation information.
E.g. use the command '${Black}$SCRIPT help ${Blue}${Italic}container_name${Reset} ...'.

An alternative is to use Portainer docker container to create,
add/delete configuration items to the container, stop and restart, update docker containers.
And use '${Black}help ${Italic}container_name${Reset} ...' to give hints for the container configuration items. 
Portainer is however more complex to manage.

The script will use preconfigured installation. See DOCKER array variable definitions to change them if needed.
Docker container may use a serial dongle device. The group needed to access it is automatically discovered and added as group membership for the container. E.g. dialout. A reboot maybe required to activate user and group id mapping in hte OS kernel.

${Black}TO DO${Reset}:
- identify and use an available and running MQTT service on local network.
- if container is already installed use the container configuration.
- if USER has set other language as en output in USER LANGUAGE (Use trans?).
- Use translate-shell for audio output?
"
        if (( ${#SERVICES[@]} > 0 ))
        then
            echo -e "\n${Black}Available and configured debian installable services${Reset}:"
            for CNTR in ${!SERVICES[@]}
            do
               [ -z "${CNTR/*,*/}" ] && continue
               printf "  ${Blue}%-16s${Reset}\n     %s\n" "${CNTR}" "${SERVICES[$CNTR]}."
            done
            echo -e "Manage the debian service via CLI command (remote ssh):\n  ${Black}sudo systemctl {start|restart|stop|status|enable} ${Italic}service_name${Reset}."
        fi
        if echo "$CNTRS" | grep -q '[a-z][a-z0-9]'
        then
            echo -e "\n${Black}Available and configured docker containers${Reset}:"
            for CNTR in ${CNTRS}
            do
               printf "  ${Blue}%-16s${Reset}\n    %s\n" "${CNTR}" "${DOCKERS[$CNTR]}."
            done
            echo -e "Manage docker containers via CLI commands: ${Black}docker {ps|restart|stop|status|exec} ${Italic}container_name${Reset}'.\nAnd/or use 'portainer' or 'wud'. Remote accessable."
         fi
    fi
    if [ -z "$1" ] ; then exit 0 ; fi
    
    local Y=yes                            # show installation information for a container
    if (( ${LEVEL[$MSG]} >= ${LEVEL[QUIET]} ))
    then
         Y=                                # do not show installation detailed info
    fi
    for CNTR in $@
    do
        if [ -z "${CNTR/#-*/}" ]
        then
            echo   -e "Option '${Italic}$CNTR${Reset}' is not a supported option? Skipped."
            continue
        fi
        if [ "${CNTR,,}" = defaults ]
        then
             HELP $DEFAULTS
             continue
        fi 
        if echo " autofs backup archive dump restore " | grep -q "${CNTR}"
        then
             BACKUP_HELP
             continue
        fi
        #  HELP container_name
        if echo $CNTRS | grep -q "${CNTR}"
        then
            if [ -n "$Y" ]                # not quiet level: more detailed info
            then
                if systemctl --quiet is-active docker
                then
                    # is container running?
                    if ${SUDO}docker ps --format '{{.Names}}' | grep -q "${CNTR}"
                    then
                        echo -e "Docker container '${Italic}${CNTR}${Reset}' is ${Black}already installed and running${Reset}."
                    elif ${SUDO}docker inspect "${DOCKERS[${1},IMAGE]:-None}" 2>/dev/null | grep -q "${DOCKERS[${1},IMAGE]:-None}"
                    then
                        echo -e "Docker container '${Italic}${CNTR}${Reset}' ${Black}image is installed${Reset} and ${Red}inactive${Reset}."
                    fi
                else
                    echo -e "${Black}Docker is not running or not installed${Reset}. The script also installs '${Italic}docker${Reset}'."
                fi
            fi

            if [ -n "${DOCKERS[${CNTR},MEM]}" ]
            then
                    echo -e "To install and run the container ca ${DOCKERS[${CNTR},MEM]} MB diskspace (package+oprational) is needed."
            fi
            if [ -n "${DOCKERS[${CNTR},PREP]}" ]
            then
                 echo -e "${Black}Before installation some notes${Reset}:\n${DOCKERS[${CNTR},PREP]}"
            fi
            [ -z "$Y" ] || echo -e "Alternative to install docker image: '${Black}docker pull ${DOCKERS[${CNTR},IMAGE]}${Reset}' followed by"
            echo -e "How the docker container '${Black}${CNTR}${Reset}' is installed and activated via run command:"
            if [ -n "${DOCKERS[${CNTR},USER]}" ] && ! grep -q "^${DOCKERS[${CNTR},USER]:-root}:" /etc/passwd
            then
                 echo -e "Container user ${Black}'${DOCKERS[${CNTR},USER]:-anonymous}' as owner${Reset} will be installed. The user login is disabled."
            else
                 echo -e "Container runs as user/group ${DOCKERS[${CNTR},USER]:-anonymous}: '${Black}docker run${Reset} ${Blue}arguments${Reset}' (see CLI command)."
            fi

            CONFIG_CHECK ${CNTR:-None} INFO
            # maybe use composerize to convert run option to yaml file
            if [ -z "$Y" ]
            then
                CMD_RUN_CNTR ${CNTR} help | \
                    awk -v str="\nDocker command options to run (e.g. docker run --interactive -t) the container ${CNTR}:" '
                        BEGIN { printf("%s\n",str); }
                        /--[a-z]/{ sub("=","\t");}
                         { printf("    %s \\\n", $0);}
                         END { print "\n";}'
                echo -e "To be checked and change them in the scipt if needed so.\nDefault installation option used in the script.\nFor more info: DOCKERS[${CNTR}] section."
            fi
            if [ -n "${DOCKERS[$CNTR,AFTER]}" ]
            then
                 echo -n -e "${Black}After installation${Reset}:"
                 echo "${DOCKERS[$CNTR,AFTER]}"
            fi
            echo -e "Manage docker containers via CLI command:\n  '${Black}docker {ps|restart|stop|status|exec} ${Italic}$CNTR${Reset}'.\nOr use (remote) '${Black}portainer${Reset}' or '${Black}wud${Reset}'."
            echo -e "For more information managing docker containers see: https://linuxconfig.org/?s=docker ."

        elif echo "${!SERVICES[@]}" | sed 's/[a-z][a-z0-9]*,[A-Z][A-Z]*//g' |  grep -q "${CNTR}"
        then
            echo -e "${Black}${CNTR}${Reset}:\n${SERVICES[$CNTR]}"
            systemctl --quiet is-active ${CNTR}       # check already installed/running
            case $? in
            4)
            echo -e "${Black}${CNTR}${Reset} is not installed or active.\nWill install it as debian system service."
            ;;
            1|2|3)
            echo -e "${Purple}${CNTR}${Reset} is installed and ${Red}not active${Reset}."
            ;;
            0)
            echo -e "${Blue}${CNTR}${Reset} is installed and active."
            ;;
            esac
            if [ -n "${SERVICES[${CNTR},PREP]}" ]
            then
                echo -e "${RED}Preparations for installing ${CNTR}${Reset}:\n${SERVICES[${CNTR},PREP]}"
            fi
            if [ -n "${SERVICES[${CNTR},AFTER]}" ]
            then
                echo -e "${RED}Information after installing ${CNTR}${Reset}:\n${SERVICES[${CNTR},AFTER]}"
            fi
            echo -e "Manage the debian service via CLI command (remote ssh):\n  ${Black}sudo systemctl {start|restart|stop|status|enable} ${Italic}$CNTR${Reset}."
            echo -e "Change default $CTNR configuration in local configuration file in /etc/$CNTR/ or\nin this script '${SCRIPT}'."
            declare -i CNT=0 ; local OPTION
            for OPTION in ${!SERVICES[@]}
            do
                if ! echo "$OPTION" | grep "^${CNTR},[A-Z][A-Z]*" | grep -q -P -v ',(PREP|AFTER)$'
                then continue ; fi 
                (( CNT++ < 1 )) && echo -e "To be checked and change them in the scipt if needed so.\nDefault installation option used in the script.\nFor more info see ${SCRIPT} the SERVICES[${OPTION/*,/}] section."
                echo "Option: ${Black}${OPTION/*,/}${Reset}: '${Black}${SERVICES[$OPTION]}${Reset}'"
            done
        else
            echo -e "Name '${Red}$CNTR${Reset}' is not defined in list of docker conter names or OS system services."
        fi
    done
    exit 0
}

# installs docker. Command maybe redone as 'docker' group id is added to $USER
# from https://github.com/sukesh-ak/setup-mosquitto-with-docker/blob/main/install-docker.sh
# ref: https://docs.docker.com/engine/install/debian/#install-using-the-repository
# docker service is not installed to be remotely accessable for security reasons.
#
# check if docker is running and managing containers
function TEST_DOCKER() {
    # Create hello world container to test :) 
    if ! ${SUDO}docker run hello-world 2>&1 | grep -q  'Hello from Docker'
    then
        MESSAGE EMERG "Docker service failed to install." #exit 1
    else
        MESSAGE INFO "Check docker is running OK"
    fi
    return 0
}

function CONFIG_DOCKER(){
    local SRVR=${1:-docker} RTS=0
    
    # install docker add on applications and/or libraries
    if [ -n "${SERVICES[$SRVR,ADDON]}" ]
    then
        MESSAGE INFO "Docker add on's installation: ${SERVICES[$SRVR,ADDON]// /, }."
        ! APT::install ${SERVICES[$SRVR,ADDON]} && MESSAGE WARNING "Docker add on (${SERVICES[$SRVR,ADDON]// /, }) failed."
    fi

    if ! [ -d "${DOCKERDIR}" ]                 # check if docker containers directory exists
    then
        MESSAGE NOTICE "Created directory '${DOCKERDIR}' where docker data reside."
        ${SUDO:-sudo} mkdir -p "${DOCKERDIR}"  # if not create the directory
    fi
    if ! grep -q '^docker:' /etc/group
    then
        ${SUDO:-sudo} groupadd docker 
    fi
    if ! grep -q "^docker:.*$USER" /etc/group
    then
        MESSAGE NOTICE "To avoid 'sudo' user '$USER' is added to the group 'docker'."
        ${SUDO:-sudo} usermod -aG docker $USER
        MESSAGE NOTICE "Group membership 'docker' is only activated after next login."
    else
        SUDO=                                                # docker command is now available
    fi

    if echo "${SERVICES[docker,PORT]/ */}" | grep -q '2375'  # remote docker commands (unsecured)
    then
        MESSAGE MOTICE "Docker deamon: adding remote commands on port ${SERVICES[docker,PORT]/ */}."
        if ! [ -s /etc/docker/deamon.json ]                  # add local deflt docker deamon configuration
        then                                                 # listen on all interfaces
            echo '{"hosts":["tcp://0.0.0.0:2375","unix:///var/run/docker.sock"]}' >${TMP_DIR}/deamon.json
        else                                                 # change current dockerd configuration
            if which jq 2>/dev/null || APT::install jq       # need jq to merge json config file
            then
                (cat /etc/docker/deamon.json ; echo '{"hosts":["tcp://0.0.0.0:2375","unix:///var/run/docker.sock"]}' ) | \
                    jq -s -c add >${TMP_DIR}/deamon.json
            fi
        fi
        if [ -s ${TMP_DIR}/deamon.json ]                     # install local dockerd config file
        then
            ${SUDO:-sudo} mv ${TMP_DIR}/deamon.json /etc/docker/deamon.json
            ${SUDO:-sudo} docker restart >/dev/null
        else
            MESSAGE WARNING "Docker deamon configuring remote installation failed."
            RTS=1
        fi
    elif [ -n "${SERVICES[docker,PORT]/ */}" ] ; then
        MESSAGE WARNING "Unsupported docker remote port: ${SERVICES[docker,PORT]/ */}."
        RTS=1
    fi

    ! TEST_DOCKER && RTS=1

    return $RTS
}

# check on anonimous message acceptation for subscribing and publishing
function TEST_MOSQUITTO() {
    if ! which mosquitto_sub 2>/dev/null || ! which mosquitto_pub 2>/dev/null
    then
        MESSAGE ERR "Unable to test mosquitto: installed MQTT subscribe or publish?"
        return 1
    fi
    function MQTT_sub() {
        local mesg=NOTok
        mesg=$(mosquitto_sub --host ${HOSTIP} -t test -C 1 2>/dev/null)
        [ "$mesg" = OK ] && return 0
        return 1
    }

    MQTT_sub &
    local subproc=$! ; sleep 2
    if ! mosquitto_pub --host ${HOSTIP} -t test -m OK --quiet
    then
         MESSAGE ALERT "Mosquitto service is not accepting anonymous messages.\n Check logging mosquitto."
         kill $subproc
         return 1
    fi
    wait $subproc ; subproc=$?
    MESSAGE INFO "Mosquitto is accepting messages."
    if (( "${subproc:-0}" > 0 ))
    then
         MESSAGE ALERT "Mosquitto service is not publising messages.\nCheck logging mosquitto."
         return 1
    else
         MESSAGE INFO "Mosquitto is publishing messages."
    fi
    return 0
}


# configure mosquitto as used by zigbee2mqtt and other containers
function CONFIG_MOSQUITTO() {
    # just for debugging purposes install mosquitto clients
    ! which mosquitto_sub >/dev/null 2>/dev/null && APT::install ${SRVR}-clients

    # authentication of subscribers and publishing clients
    if [ -n "${SERVICES[mosquitto,USER]/:*/}" ]
    then
        MESSAGE NOTICE "Change user/pwd mosquitto with 'man mosquitto_passwd' (/etc/mosquitto/pwdfile)"
        MESSAGE NOTICE "See 'man mosquitto.conf' for more security configuration info."
        MESSAGE NOTICE "You need to change the mosquitto conf file in /etc/mosquitto/conf.d."
        ${SUDO:-sudo} touch /etc/mosquitto/pwfile ; ${SUDO:-sudo} chmod 640 /etc/mosquitto/pwfile
        ${SUDO:-sudo} mosquitto_passwd -b /etc/mosquitto/pwfile "${SERVICES[mosquitto,USER]/:*/}" "${SERVICES[mosquitto,USER]/*:/}"
    else
        MESSAGE NOTICE "For security:\n    add USER to mosquitto: sudo mosquitto_passwd -c /etc/mosquitto/pwfile USER"
        MESSAGE NOTICE "You may need to change the mosquitto conf file in /etc/mosquitto/conf.d."
    fi
    local ANONIMOUS=true
    if echo "${SERVICES[mosquitto,CLIENT]}" | grep -q ':' && [ -z "${SERVICES[mosquitto,CLIENT]/*:/}" ] # false if password is defined?
    then 
        if read -p "Run MQTT with client permissions anonimous? Yes|no: " -t 30 ANONIMOUS
        then
            if [ -z "${ANONIMOUS/[Yy]*/}" ]
            then ANONIMOUS=true
            else ANONIMOUS=false
            fi
        fi
        echo -e "${Cuu1}${El}" >$VERBOSE
    fi
    # Another mosquitto service is running? E.g. multiple zigbee2mqtt services.
    # One may need to add bridge modus in the config file.
    # Or mqtt filter service in the config file!
    MESSAGE INFO "MQTT client access anonimous is '$ANONIMOUS'."
    MESSAGE NOTICE "Configuring MQTT file for HAS: ${SERVICES[mosquitto,CONF]}."
    ${SUDU:-sudo} touch ${SERVICES[mosquitto,CONF]}
    echo "# needed for home assistant, disable/enable allow_anonimous
${SERVICES[mosquitto,USER]/[a-zA-Z]*/user ${SERVICES[mosquitto,USER]/:*/}}
#persistence_file mosquitto.db
#persistence_location
#log_dest stderr
#log_type error
#log_type warning
#log_type notice
#log_type information
#acl_file
#restart_timeout 5 30
#try_private true
pid_file /run/mosquitto/mosquitto.pid
$(for P in ${SERVICES[mosquitto,PORT]} ; do echo "listener $P" ; done)
#persistence true
#persistence_location /var/lib/mosquitto/
log_dest file /var/log/mosquitto/mosquitto.log
allow_anonymous $ANONIMOUS
" | ${SUDO:-sudo} sed -e "w ${SERVICES[mosquitto,CONF]}" -e d
    ${SUDO:-sudo} sed -i -e 's/^persistence/# persistence/' -e 's/^user/# user/' -e 's/^log_dest/# log_dest/' /etc/mosquitto/mosquitto.conf

    if [ -n "${SERVICES[mosquitto,BRIDGE]}" ]
    then
        echo "# Description
# Bridge to and from client broker running on pironman: HAS

#log_type debug

# Unique name for this connection instance
connection OT-to-IT
# The IP/Domain and Port of the remote broker you want to mirror
address ${SERVICES[mosquitto,BRIDGE]}
keepalive_interval 60

# Clear the session on reconnect to avoid mismatched state issues
cleansession false

# Tells the remote broker that this connection is a bridge. 
# Helps with loop detection and proper propagation of retained messages.
try_private true

# Define what to mirror:
# Syntax: topic <pattern> <direction> <QoS> <local-prefix> <remote-prefix>
# Setting "both" synchronizes both sides. Using "0" maps the topic trees exactly.
topic # both 0 \"\" \"\"
#topic # in 0 down/ to-level/02/line/
#topic # out 0 up/ from-level/02/line/

# start type
#start_type automatic

# Optional: Remote authentication (uncomment if the remote broker requires it)
remote_username bridge
remote_password klote2bridge
#bridge_protocol_version mqttv311
#bridge_protocol_version mqttv50

# bridge secure: default false
bridge_insecure true
#bridge_cafile /etc/ssl/certs/ssl-cert-snakeoil.pem
#bridge_certfile /etc/ssl/certs/ssl-cert-snakeoil.pem
#bridge_keyfile /etc/ssl/private/ssl-cert-snakeoil.key
" | ${SUDO:-sudo} sed -e "w /etc/mosquitto/conf.d/bridge.conf" -e d
         MESSAGE NOTICE "Installing mosquitto bridging from ${SERVICES[mosquitto,BRIDGE]}."
    fi    
    if ! ${SUDO:-sudo} systemctl --quiet restart mosquitto >/dev/null
    then
         MESSAGE ALERT "Failed to restart mosquitto service.\nCheck journal and logging: e.g. run 'mosquitto -v -c /etc/mosquitto/mosquitto.conf'"
         return 1
    fi

    if $ANONIMOUS && TEST_MOSQUITTO            # check if anonimous messages are accepted
    then
        LOGGER NOTICE "Mosquitto service is configured anominous messages."
    else
        LOGGER NOTICE "Mosquitto is configured and is not accepting anonimous messages."
    fi
    MQTT_HOST=localhost                        # force to use localhost for local MQTT traffic
    return 0
}

# install autofs e.g. docker containers local backup NAS archive via smb
# SMB=//lunar/HAS.161
# CRED=homeassistant,klote2HAS
# /etc/auto.master add: /- /etc/autofs.SMB.shares --timeout 15 browse
# using samba smb conventional authorisation. Alternative is Kerberos.
# /etc/autofs.SMB.shares: ${BACKUP_DIR} -fstype=cifs,rw,username=${CRED/,*/},password=${CRED/*,/},dir_mode=0750,file_mode=0640 :$SMB
# /etc/autofs.SMB.shares: ${BACKUP_DIR} -fstype=cifs,rw,credentials=/etc/autofs.SMB.credentials,dir_mode=0750,file_mode=0640 :$NAS_SMB
function CONFIG_AUTOFS() {
    if ! [ -d /etc/auto.master ] && \
            [ -z "${SERVICES[autofs,SHARE]}" ] && [ -z "${SERVICES[autofs,CLIENT]}" ]
    then
        MESSAGE ERR "Service 'autofs' does not exists or no SMB share or credentials defined. Skip configuration."
        return 1
    fi
    ${SUDO:-sudo} mkdir -p ${BACKUP_DIR}         # using container backup dir as share
    if [ -s /etc/autofs${SERVICES[autofs,SHARE]//\//.}.shares ]  || [ -s /etc/autofs${SERVICES[autofs,SHARE]//\//.}.credentials ]
    then
        MESSAGE NOTICE "Will overwrite /etc/autofs${SERVICES[autofs,SHARE]//\//.}.{shares,credentials}."
    fi
    MESSAGE INFO "Changing service 'autofs' configuration SMB files: /etc/autofs${SERVICES[autofs,SHARE]//\//.}.{shares,credentials}."
    # add SAMBA smb NAS file sharing (docker container local archives
    (cat /etc/auto.master ; echo "
# Docker containers remote NAS share. Added $(date '+%Y-%m-%d')
/- /etc/autofs${SERVICES[autofs,SHARE]//\//.}.shares --timeout 15 browse
" ) | \
    ${SUDO:-sudo} sed -e "w /etc/auto.master" -e d
    # create/overwrite smb share configuration for BACKUP_DIR
    echo "${BACKUP_DIR} -fstype=cifs,rw,credentials=/etc/autofs${SERVICES[autofs,SHARE]//\//.}.credentials,dir_mode=0750,file_mode=0640 :${SERVICES[autofs,SHARE]//\//.}" | \
        ${SUDO:-sudo} sed -e "w /etc/autofs${SERVICES[autofs,SHARE]//\//.}.shares" -e d
    # define smb credentials file
    echo -e "username=${SERVICES[autofs,CLIENT]/:*/}\npassword=${SERVICES[autofs,CLIENT]/*:/}" | \
        ${SUDO:-sudo} sed -e "w /etc/autofs${SERVICES[autofs,SHARE]//\//.}.credentials" -e d
    ${SUDO:-sudo} chmod 600 /etc/autofs${SERVICES[autofs,SHARE]//\//.}.credentials

    ${SUDO:-sudo} systemctl restart autofs

    # test if smb archive can be accessed we need smbclient samba application
    if ! which smbclient &>/dev/null ; then APT::install smbclients ; fi
    MESSAGE NOTICE "Test 'autofs' for SMB shared archives."
    if ! touch ${BACKUP_DIR}/testSMB || \
       ! smb-client --user=${SERVICES[autofs,CLIENT]/:*/}%${SERVICES[autofs,CLIENT]/*:/} --command='rm testSMB' ${SERVICES[autofs,SHARE]} 
    then
        MESSAGE ERR "Service 'autofs' failed on using NAS archive via ${BACKUP_DIR} and ${SERVICES[autofs,SHARE]}."
        return 1
    fi
    return 0
}

# ********************************************** install an OS system service deamon ************
# install an OS system service
function INSTALL_SERVICE() {
    local SRVR=${1}
    if [ -n "${SERVICES[$SRVR,PORT]}" ] && LISTENING "${SERVICES[$SRVR,PORT]}"
    then
         MESSAGE WARNING "There is already an $SRVR service running. Port (${SERVICES[$SRVR,PORT]/ */}. Skipping installation."
    else # install service via apt
         ! APT::install $SRVR && return 1
    fi

    if ! CONFIG_${SRVR^^}                       # configuring mosquitto credentials, etc.
    then
        MESSAGE ERR "Failed to configure $SRVR, check manually /etc/$SRVR config files."
        return 1
    fi
    ${SUDO:-sudo} systemctl --quiet enable $SRVR 2>/dev/null  # start on (re)boot

    LOGGER NOTICE "Service $SRVR is OK."
    return 0
}

# check if there is enough space to install package
# optional arg2: only show free space
function CHECK_FREESPACE() {
    local CNTR=${1:-homeassistant} MINIMAL=150 ROOTDEV
    declare -i FREE=200
    # default minimal free space available for package CNTR (default HAS)
    # (too) simple detect used disk partition for the containers
    ROOTDEV="$(dirname "${DOCKERDIR}")"
    ROOTDEV=$(mount | grep " on ${ROOTDEV// /.} " | cut -d ' ' --fields=1)
    [ -z "$ROOTDEV" ] && ROOTDEV=$(mount | grep ' on / ' | cut -d ' ' --fields=1)
    if (( $? > 0 )) || [ -z "${ROOTDEV}" ] || [ -n "${ROOTDEV/\/dev\/*/}" ]
    then
        MESSAGE WARNING "Unable to detect (root) disk for docker."
        return 0
    fi
    FREE=$(lsblk -b -o FSSIZE,FSUSED,PARTTYPENAME "${ROOTDEV}" | \
            awk '/Linux/{printf("%d\n",($1-$2)/1100000); exit 0 ;}' )
    if [ -z "${FREE}" ] || (( ${FREE} == 0 ))
    then
        MESSAGE INFO "Cannot detect enough space (not Linux disk type)."
        return 0
    fi
    if [ -n "$2" ]                        # used by exploring used disk space
    then
        printf -v "$2" "%d" ${FREE}
    fi
    # needed disk space in MB
    [ -n "${DOCKERS[${CNTR}]}" ] && [ -n "${DOCKERS[${CNTR},MEM]/+*/}" ] && \
            MINIMAL="${DOCKERS[${CNTR},MEM]/+*/}"
    if (( $FREE < $MINIMAL ))
    then
        MESSAGE WARNING "Free disk space ($FREE MB) is not enough (need ${DOCKERS[${CNTR},MEM]} MB) running the container ${CNTR}."
        return 1
    fi
    return 0
}

# ##########################################################
# ############## ADD SERVICE deamon ########################
# ##########################################################
# add debian standard service (these are not docker containers)
function ADD_SERVICE(){
    local SRVR=${1} STATUS
    [ "$APT_UPGRADE_CNT" = 0:0:0:0 ] && return 1     # upgrading is turned off
    UPDATE_SYSTEM                                    # update check and eventually upgrade OS
    STATUS=$?
    [ "$SRVR" = upgrade ] && return $STATUS          # upgrade is not an active OS service deamon

    systemctl --quiet is-active ${SRVR}              # check if service deamon is running
    STATUS=$?
    case ${STATUS} in
    0)
          MESSAGE INFO "System service '${SRVR}' is already installed and running."
          LOGGER OK "System service '${SRVR}' is servicing"
          return 0
    ;;
    1)    MESSAGE ERR "Service '$SRVR' deamon is not running. Restart manually."
          return 1
    ;;
    2|3)  MESSAGE NOTICE "Service '$SRVR' deamon is installed but not running. Restarting service."
          ${SUDO:-sudo} systemctl  restart ${SRVR} ; sleep 2
          if systemctl --quiet is-active ${SRVR}
          then
              if systemctl --quiet enable ${SRVR}
              then
                  LOGGER OK "System service '${SRVR}' is servicing and enabled on reboot"
              else
                  LOGGER OK "System service '${SRVR}' is servicing"
              fi
              return 0
          else
              MESSAGE ERR "Failed to restart system service '$SRVR'. Check the service configuration."
              return 1
          fi 
    ;;
    4|*)    MESSAGE INFO "Installing and starting $SRVR service deamon."
    ;;
    esac

    MESSAGE STATE "Installing OS service ${SRVR}"
    STATUS=1
    INSTALL_SERVICE $SRVR                            # install the deamon
    STATUS=$?
    if (( $STATUS == 0 ))
    then
        INSTALLED[${SRVR}]+="\n${Green}Installed${Reset} system service ${Italic}${SRVR}${Reset}"
        [ -n "${SERVICES[$SRVR,PORT]}" ] && INSTALLED[${SRVR}]+="\n Port ${Italic}${SERVICES[$SRVR,PORT]}${Reset}."
    else
        MESSAGE SKIPPED "Failed to install system service '${Red}$SRVR${Reset}'. Skipped."
        INSTALLED[${SRVR}]+="\n${Red}Failed${Reset} to install container ${Italic}$SRVR${Reset}."
    fi
    return $STATUS
}
 
# **************************************** install a container *************************
# TO DO add better docker image version check for updates
#
# import (pull) Home Assistant docker container image. Arg: container name.
function INSTALL_IMAGE(){
    declare -i CNT=0 rts=0 ; local IMGexists=""
    if ${SUDO}docker inspect "${DOCKERS[${1},IMAGE]}" &>/dev/null
    then IMGexists=yes
    fi
    if ! CHECK_FREESPACE "${1}" ; then return 5 ; fi   # enouph disk space?
    MESSAGE NOTICE "Check and get latest container '${1}' image '${DOCKERS[${1},IMAGE]}'.\nThis takes some while..."
    # some container repros fail first time, but are succefull second trial. E.g. go2rtc pull image.
    # check if there is an update.
    # Return 0 on success, return 1 if image is already existant.
    # Return 2 if image was up to date. Return 4 on failure. Return 3 on image inspect error.
    for (( CNT=0; CNT <= 2; CNT++ ))
    do
        local M=$(( ${DOCKERS[${1},MEM]/+*/}*22/400 )) # default 22/400*Mb
        [ -n "${DOCKERS[${1},TIME]}" ] && M=${DOCKERS[${1},TIME]} # or measured secs
        BAR::secs "$M" M                               # tune guessed install time
        (( $M > 600 )) && \
           MESSAGE NOTICE "$1 container installation will take more as $(( $M/60 +1 )) minutes!."
        BAR::START "Pull $1 image:" ${M:-30} DOC
        if ! ${SUDO}docker pull "${DOCKERS[${1},IMAGE]}" 2>&1 | tee ${TMP_DIR}/pull | \
                grep -P -v '(Download complete|Pulling fs)'
        then                  # some repros e.g. go2rtc have caching problems. Try again.
            BAR::STOP
            (( CNT < 2 )) && \
                MESSAGE WARNING "Failure $(( CNT+1 )) to pull (try $CNT) image ${DOCKERS[${1},IMAGE]}. Try again"
            ERRORS pull
            sleep 5                                    # give server some time
            rm -f ${TMP_DIR}/pull
        else
            BAR::STOP # timing
            break
        fi
    done
    if ! [ -s ${TMP_DIR}/pull ] || (( CNT >= 3 ))
    then
        MESSAGE WARNING "Failed to pull image ${DOCKERS[${1},IMAGE]}. Unknown image?"
        LOGGER ERR "Failed to pull image ${DOCKERS[${1},IMAGE]}"
        return 3
    fi
    LOGGER NOTICE "Pulled ${1}: '$(grep Status: ${TMP_DIR}/pull)'."
    if grep -q -e 'up to date' -e 'Status: Downloaded newer image' ${TMP_DIR}/pull
    then
        if [ -n "$IMGexists" ]
        then
            if ${SUDO}docker ps --format '{{.Names}}' | grep -q "${1}"  # is container running?
            then
                LOGGER NOTICE "Container image for '${1}' is up to date"
                rts=1        # still running fine, no upgrade needed
            else rts=2       # up to date, but not running
            fi
        else
            rts=6            # brand new image
        fi
    elif grep -q 'Status: Downloaded newer image' ${TMP_DIR}/pull
    then rts=6           # container image is upgraded
    fi
    # grep Status: Downloaded newer image for
    rm -f ${TMP_DIR}/pull
    # check if image is uploaded and installed as image
    if ! ${SUDO}docker inspect "${DOCKERS[${1},IMAGE]}" &>/dev/null
    then
        MESSAGE WARNING "Failed to install docker image '$1'. Archive problem?"
        return 4
    fi
    return $rts
}

# ######################################################################
# ################### archive data of a container ######################
# ######################################################################
# create a backup of data store and setup instructions for container s
# local data backup directory. optional: args container ...
function ARCHIVE(){
    local BDIR CNTR
    declare -i rts=0
    if [ -z "$1" ]      # backing up all installed containers
    then
        BDIR=$(echo ${!DOCKERS[@]} | sed 's/,[A-Z][A-Z]*//g' | \
                awk '{ for(i=1;i<=NF;i++){print $i};}' | sort | uniq )
        for CNTR in $BDIR
        do
            if [ -d "${DOCKERS[$CNTR,HOME]}" ]      # installed container dir
            then
                ARCHIVE $CNTR
                rts+=$?
            else
                continue
            fi
        done
        return $rts
    fi
    #  may need to encrypt backup data
    for CNTR in $@
    do
        BDIR=$(${SUDO:-sudo} ls ${DOCKERS[${CNTR},HOME]:-not_available} 2>/dev/null)
        if ! [ -n "$BDIR" ]
        then
             MESSAGE WARNING "Nothing to backup for container ${CNTR}. Or not existant."
             continue
        else
             BDIR=$BDIR
        fi
        declare -i CNT=0
        if [ ! -d "${BACKUP_DIR}/${CNTR}" ]
        then
            ${SUDO:-sudo} mkdir -p "${BACKUP_DIR}/${CNTR}"
        else
            CNT=$(${SUDO:-sudo} find "${BACKUP_DIR}/${CNTR}" -maxdepth 1 -name 'Backup*.tgz' | wc -l) 
            if (( ${CNT:-0} > 3 ))
            then                          # retain some, remove oldest, but retain 3 files
                CNT-=3
                CNT=$(${SUDO:-sudo} find "${BACKUP_DIR}/${CNTR}" -maxdepth -name 'Backup*.tgz' -print '%T+ %p\n' | sort | cut -f 2 -d ' ' | head -n $CNT )
                MESSAGE INFO "Removing backups ($CNT) of docker container '${CNTR}'."
                rm -f ${CNT}
            fi
        fi
        MESSAGE INFO "Available backups for '${CNTR}', data: ${BDIR// /, }."
        local FBACKUP="${BACKUP_DIR}/${CNTR}/Backup-$(date +%Y-%m-%dH%H).tgz"
        MESSAGE NOTICE "Pause and backing up container data ${CNTR} HOME to '${Blue}$FBACKUP${Reset}'."
        # ${SUDO}docker ${CNTR} stop ; ${SUDO}docker ${CNTR} wait
        ${SUDO}docker ${CNTR} pause   # better to stop and missing events? 
        ${SUDO:-sudo} tar --directory=${DOCKERS[${CNTR},HOME]} -czf "$FBACKUP" .
        rts+=$?
        # ${SUDO}docker ${CNTR} start
        ${SUDO}docker ${CNTR} unpause
    done
    return $rts
}

# stop running container. ARG: container name
function STOP_CONTAINER(){
    local ONE
    declare -i RTS=0
    for ONE in $@
    do
        if ${SUDO}docker ps --format "{{.Names}}" | grep -q "${ONE}"
        then
            MESSAGE INFO "Stopping container '$ONE' ..."
            if ! ${SUDO}docker stop "${ONE}" >/dev/null
            then
                MESSAGE WARNING "Unable to stop container '${ONE}'."
                RTS+=1
                continue
            fi
        fi
    done
    return $RTS  # the container $1 is not running anymore
}

# #######################################################################
# ################ DELETE CONTAINER ############## CLEANUP ##############
# #######################################################################
# delete home and user credentials of a container from the system
function DELETE_CONTAINER(){
    local CNTR=${1:-None}
    if [ -n "${DOCKERS[$CNTR,USER]/:*/}" ] && grep -q "${DOCKERS[$CNTR,USER]/:*/}:" /etc/passwd
    then
        ${SUDO:-sudo} deluser --quiet --remove-home ${DOCKERS[$CNTR,USER]/:*/}
        MESSAGE WARN "Removed user:group ${DOCKERS[$CNTR,USER]} home and local data from system."
    fi
}

# stop and remove installed running container and image. ARG: name or image name/ID
function REMOVE_IMAGE(){
    local ONE IMAGE
    for ONE in $@
    do
        if ${SUDO}docker inspect "$ONE" --format "{{.Name}}" &>/dev/null
        then
            STOP_CONTAINER "$ONE"                      # stop running container
            ${SUDO}docker rm "$ONE"                    # remove the docker container
        fi
        IMAGE=$(${SUDO}docker image ls --all --format table 2>/dev/null | awk -v CNT=0  "/${ONE:-UNKOWN}/{ if( CNT++ == 0) { print \$3; }} END { if( CNT > 1) { exit(CNT); }}") 
        if (( $? > 1 )) && [ -n "$IMAGE" ]
        then
            MESSAGE WARNING "Found more as one image with name like '$ONE'.\nUsing '$IMAGE' id."
        fi
        if [ -n "$IMAGE" ]
        then
            if ! ${SUDO}docker rmi ${IMAGE} &>/dev/null  # remove image
            then
                MESSAGE WARNING "Unable to remove container image for '${ONE}'."
            else
                MESSAGE INFO "Removed docker container '${ONE}' (image '${IMAGE}') from docker."
            fi
        else
            MESSAGE WARNING "Unable to find image for of docker container $CNTR."
        fi
        continue
    done
    return 0
}

# ****************** here all docker problems just start **************************
# zigbee2mqtt MQTT service URL and credits configuration
# zigbee2mqtt configuration via environment settings iso via configuration.yaml
# see for more: https://www.zigbee2mqtt.io/guide/configuration/mqtt.html
function ZIGBEE2MQTT_MQTT(){
    local ITEM PRT CRED=${SERVICES[mosquitto,CLIENT]} INFO=$1
    local MQhost=${MQTT_HOST}
    if [ "${INFO^^}" = INFO ]
    then INFO=INFO ; shift                          # info only eg called from HELP fie 
    fi
    [ -z "$CRED" ] && CRED=${USER_CRED}             # use prefered USR credentials
    for ITEM in $@
    do
        case "$ITEM" in
          server)
            for PRT in ${SERVICES[mqtt,PORT]}       # localhost in docker needs a host alias
            do
                if [ -z "${MQhost}" ] && [ "$INFO" != INFO ]
                then                                # search for a remote host
                    MQhost=$(SEARCH::service ${PRT/MQTT/1833})
                    [ -z "$MQhost" ] && continue
                elif ! LISTENING ${PRT/MQTT/183} ${MQhost/*localhost*/localhost}
                then continue
                fi
                if [ -n "${MQhost}" ]
                then
                     MESSAGE NOTICE "Using MQTT service: mqtt://${MQhost/*localhost*/localhost.internal}:${PRT/MQTT/1883}."
                     echo "  server: mqtt://${MQhost/*localhost*/localhost.internal}:${PRT/MQTT/1883}"
                     break
                fi
                PRT=''
            done
            [ -z "$PRT" ] && \
               MESSAGE WARNING "No running MQTT service (mosquitto?), detected.\nService is needed for zigbee2mqtt or configure a remote one." && \
               return 1
          ;;
          user)
            if [ -n "${CRED/:*/}" ]
            then
                echo "  user: ${CRED/:*/} "
                MESSAGE NOTICE "Zigbee2mqtt MQTT user authorized: ${CRED/:*/}."
            else
                echo "  # user: anonimous"
                MESSAGE WARNING "Zigbee2mqtt MQTT user authorisation anonymous."
            fi
            ;;
          password)
            if [ -n "${CRED/*:/}" ]
            then
               echo "  password: ${CRED/:*/}"
               MESSAGE DEBUG "Zigbee2mqtt MQTT authorisation password ${CRED/*:/}."
            else
               echo "  # password: acacadabra"
               [ -n "${CRED/:*/}" ] && MESSAGE WARNING "Zigbee2mqtt MQTT authorisation user ${CRED/:*/}: no password!"
            fi
            ;;
        esac
    done
    return 0
}

# add environment variable settings to env run CLI command
# DEPRECIATED
function ENV_ZIGBEE2MQTT_CONFIG() {
    local CONFIGS ITEM
    CONFIGS+="AVAILABILITY_ENABLED=true"   # sets availability of a device
    CONFIGS+=$( ZIGBEE2MQTT_MQTT )         # sets MQTT access
    CONFIGS+=$( ZIGBEE2MQTT_DEVICE )       # sets Zigbee dongle device
    if [ -n "$DEBUG" ]                     # sets loglevel from info (default) to debug
    then
        CONFIGS+="ADVANCED_LOG_LEVEL=debug "
    fi
    for ITEM in ${CONFIGS}
    do
       if [ -z "$ITEM" ] || ! [ -n "${ITEM/*_*=*/}" ] ; then continue ; fi
       DOCKERS[zigbee2mqtt,ENV]+="
            --env=ZIGBEE2MQTT_CONFIG_${ITEM}
"
   done
   return 0
}

# download current default zigbee2mqtt configuration yaml file
# arg1: output file e.g. /dev/stdout
# github: Koenkk/zigbee2mqtt
function ZIGBEE2MQTT_DFLT() {
    local CONF=${1:-/dev/stdout}
    local GITHUB=https://raw.githubusercontent.com/Koenkk/zigbee2mqtt/refs/heads/master/data/configuration.example.yaml
    echo -e "# downloaded $(date +%Y-%m-%d) default config file\n# from: $GITHUB" >>${CONF}
    if ! wget -q --output-document=- "${GITHUB}" >>${CONF}
    then
         MESSAGE WARNING "Failed to download default yaml configure file.\nUsing own default."
         echo "version: 5" >>${CONF}
    fi
    return 0
}

# check if python3 lib ruamel.yaml exists
function YAML_LIB_INSTALLED() {
    if ! python3 -c '
try: from ruamel.yaml import YAML
except: raise Exception("No YAML library installed.")
'      </dev/null 2>/dev/null   
    then return 1
    else return 0
    fi
}

# merge yaml files via python3 script
# merge arg1, arg2 (dflt stdin) into arg3 (dflt stdout)
function YAML_MERGE() {
    if [ -z "$1" ] ; then return 1 ; fi 
    if ! YAML_LIB_INSTALLED
    then
         if ! ${SUDO:-sudo} apt install python3-ruamel.yaml -y &>/dev/null
         then
             MESSAGE ERR "Require ruamel.yaml python lib" "Unable to intall it"
             return 1
         else
             MESSAGE INFO "Needed ruamel.yaml python lib: intalled."
         fi
    fi
    python3 -c '
#!/usr/bin/python3
# merge yaml files: join_yaml.py fileIN1 fileIN2 ... fileOUT
try: from ruamel.yaml import YAML
except: raise Exception("No YAML library found. Install ruamel.yaml")
import sys
if len(sys.argv) < 4: raise Exception("need at 2+ input files and output file")

yaml = YAML()
try:
    for i in range(1,len(sys.argv)-1):              # combine files
        with open(sys.argv[i], "r", encoding = "utf-8") as yaml_file:
            if i < 2: data = yaml.load(yaml_file)   # original
            else: data.update(yaml.load(yaml_file)) # update
    with open(sys.argv[-1], "w") as yaml_output:    # write out yaml
        yaml.dump(data, yaml_output)
except: Exception("YAML merge failure.")
'   $1 ${2:-/dev/stdin} ${3:-/dev/stdout} 2>/dev/null
    return $?
}
    
# if configuration.yaml does not exists download dist default, merge with local conf items
# else just use old config file. TO DO: merge with update items.
# TO DO: ask to update exiting configuration.yaml file and update the file
# arg1: empty or called from CLI help argument: PRETTY PRINT formation
function ZIGBEE2MQTT_CONF() {
    local INF=${1}                                  # only HELPINFO? PRT only
    local CONF=${DOCKERS[zigbee2mqtt,DATA]/:*/}
    local TYPE BRATE RTSCTS DBG=${DEBUG/?*/debug}
    local DEVDISCOVERY=true                         # sets home asstsatant device discovery
    MESSAGE INFO "Home Assistant device discovery: ${DEVDISCOVERY:-turned off}."
    CONF=${DOCKERS[zigbee2mqtt,HOME]}/${CONF/\/*\//}/configuration.yaml
    if ! [ -s ${CONF} ]
    then                                            # create a default config yaml file
        ZIGBEE2MQTT_DFLT ${TMP_DIR}/dflt-conf.yaml  # get default config file
        # define local configuration.yaml changes
        if ls /dev/serial/by-id 2>/dev/null | grep -q -P "(Sonoff_Zigbee)"
        then
            BRATE=115200 ; RTSCTS=false             #elif NaBu dflt: BRATE=460800 RTSCTS=true
        fi
        echo -e "
# Local updates via container install d.d. $(date '+Y-%m-%d %H:%M')
frontend:
  enabled: true
  port: 8080
# Home Assistant integration (MQTT discovery)
homeassistant:
  enabled: ${DEVDISCOVERY:-false}
  # MQTT local settings (use localhost.internal iso localhost)
mqtt:
  base_topic: zigbee2mqtt
$(ZIGBEE2MQTT_MQTT ${INF/?*/INFO} server user password)
# Serial settings, only required when Zigbee2MQTT fails to start with:
#   USB adapter discovery error (No valid USB adapter found).
serial:
  port: /dev/ttyACM0
  adapter: ${TYPE:-ember}
  baudrate: ${BRATE:-460800}
  rtscts: ${RTSCTS:-true}
# Periodically check whether devices are online/offline
availability:
  enabled: true
# Advanced settings
advanced:
  log_level: ${DBG:-info}
  channel: 11
  network_key: GENERATE
  pan_id: GENERATE
  ext_pan_id: GENERATE
"        >${TMP_DIR}/local-conf.yaml
         # merge/update dflt and local to ${CONF}
         YAML_MERGE ${TMP_DIR}/dflt-conf.yaml ${TMP_DIR}/local-conf.yaml ${TMP_DIR}/update-conf.yaml
         if [ -n "$INF" ]
         then
             echo -e "Zigbee2mqtt localized configuration.yaml file: ${CONF}" >${VERBOSE}
             if (( ${LEVEL[$MSG]} < ${LEVEL[WARNING]} ))
             then
                     (echo "#----"; cat ${TMP_DIR}/update-conf.yaml; echo "#----") >${VERBOSE}
             fi
         else
             ${SUDO:-sudo} mv --force ${TMP_DIR}/update-conf.yaml ${CONF}
             if [ -n "${DOCKERS[zigbee2mqtt,USER]/:*/}" ]
             then
                 ${SUDO:-sudo} chown ${DOCKERS[zigbee2mqtt,USER]/:*/}:${DOCKERS[zigbee2mqtt,USER]/:*/} ${CONF}
             fi
             ${SUDO:-sudo} chmod 664 ${CONF}
             MESSAGE INFO "Created (updated) zigbee2mqtt configuration file: ${CONF}."
         fi
         rm -f ${TMP_DIR}/{dflt,local,update}-conf.yaml
    else
         MESSAGE WARNING "Using existing zigbee2mqtt yaml config file."
         MESSAGE NOTICE "Change network_key and expan_id to GENERATE in configuration yaml file if needed so."
    fi
    if [ -n "$DEBUG" ]
    then
        (echo -e "Content ${CONF} yaml file:\n#----"; cat ${CONF}; echo "#----") >>$VERBOSE
    fi
    return 0
}

# get device for a container. Try automatic detect for serial dongle
# arg1: container name, arg2: empty or HELP information only called from CLI help argument
function GET_DONGLE(){
     local DONGLE rts=0 INF=$2
     case "${1}" in
         zigbee2mqtt)
             if ! [ -d /dev/serial/by-id/ ]
             then
                 DONGLE=/dev/serial/by-id/FAKE_ZIGBEE_DONGLE_SERIAL_NR
                 MESSAGE ${INF:-WARNING} "${Red}No Zigbee dongle found${Reset}.\nUsing e.g. a fake one: ${Red}$DONGLE${Reset}?"
             else 
                 DONGLE=$(ls /dev/serial/by-id/ | grep -P "$ZIGBEE_DONGLES" | head -1)
                 DONGLE=/dev/serial/by-id/${DONGLE}
             fi
             if [ -z "${DOCKERS[$1,DEVICE]}" ] && [ -z "$DONGLE" ]
             then
                  DONGLE=/dev/ttyACM0
                  MESSAGE NOTICE "Zigbee2mqtt will use dongle '/dev/ttyACM0' as zigbee dongle."
             elif [ -z "$DONGLE" ]
             then
                  DONGLE=${DOCKERS[$1,DEVICE]/--device=/} ; DONGLE=${DONGLE/:*/}
             fi
             if ! [ -c "${DONGLE}" ]
             then
                 MESSAGE ${INF:-WARNING} "Device ${DONGLE} does not exists! Using /dev/ttyACM0"
                 echo "--device=/dev/ttyACM0:/dev/ttyACM0"
                 rts=1
             else
                 echo "--device=${DONGLE}:/dev/ttyACM0" # map real dongle to ACM0
             fi
         ;;
         *)
             if [ -n "$2" ] && [ -c "$2" ]
             then
                 echo "--device=${DOCKERS[$1,DEVICE]}:/dev/ttyUSB0"
             fi
         ;;
     esac
     return $rts
}

# BlueTooth error recovery, reset
# integration HAS: https://www.youtube.com/watch?v=ZXvcdI3mQuA
function ResetBlueTooth() {
    bluetoothctl power off
    ${SUDO:-sudo} systemctl stop bluetooth
    ${SUDO:-sudo} rfkill block bluetooth
    ${SUDO:-sudo} rfkill unblock bluetooth
    ${SUDO:-sudo} systemctl start bluetooth
    sleep 1
    ${SUDO:-sudo} bluetoothctl power on
    return $?
}

# Container may have a prepaired and updated own configuration startup file
# arg1: container name, arg2: if defined only for HELP info
function CONFIG_CHECK(){
    case "$1" in
    zigbee2mqtt)
        # configure zigbee2mqtt configuration.yaml for operational container and webGUI
        ZIGBEE2MQTT_CONF $2
        return $?
    ;;
    esac
    return 0
}

# restore docker container
# get file with archived local container data from dump directory or user input
# arg1: container_name, ADD_CONAINER function will use this data
# collect into ARCHIVED[container_name]=archived_file
function GET_ARCHIVED() {
   local CNTR={1:-None} ANSWER
   declare -a FILE
   declare -i CNT=0
   if [ -n "${!ARCHIVED[@]}" ] ; then return 0 ; fi   # already done 
   if ! echo ${!DOCKERS[@]} | awk '{for(i=1;i <= NF;i++){sub(",[A-Z]*","",$i); print $i;}}' | sort -r | uniq | grep -q "^${CNTR}$"
   then                                               # unsupported container data
       MESSAGE SKIPPED "Unknown docker container $CNTR" "Skipped"
       return 1
   fi

   if [ -d "${BACKUP_DIR}/${CNTR}" ]
   then                                               # time sorted array of available archived data
       FILE=($(${SUDO:-sudo} find "${BACKUP_DIR}/${CNTR}" -maxdepth -name 'Backup*.tgz' -print '%T+ %p\n' | sort | cut -d ' ' -f 2))
   fi
   if (( ${#FILE[@]} > 0 ))
   then
       echo -e "Found in "${BACKUP_DIR}/${CNTR}" ${#FILE[@]} backups (youngest first):" >>$VERBOSE
       for (( CNT=0; CNT < ${#FILE[@]} ; CNT++ ))
       do
           echo -e "${Red}$CNT${Reset}\t${FILE[$CNT]}" >>$VERBOSE
       done
       read -p "Enter which number? ${#FILE[@]} or enter path/filename or leave it blank (none): " -t 30 ANSWER
       echo -e "${Cuu1}${El}" >$VERBOSE
   fi
   if [ -n "$ANSWER" ]
   then
       ARCHIVED[$CNTR]=${FILE[$ANSWER]}
   else
       read -p "Enter your backup file (compressed) tar file: " -t 30 ANSWER
       echo -e "${Cuu1}${El}" >$VERBOSE
       if [ -z "$ANSWER" ] ; then return 1 ; fi
       if ${SUDO:-sudo} file -z "${ANSWER:-NoNe}" | grep -q 'POSIX tar'
       then
           ARCHIVED[$CNTR]="$ANSWER"
           return 0
       fi
   fi
   MESSAGE WARNING "Unable to locate archived tar file for contaner $CNTR."
   return 1
}

# restore archived or config data for a docker container
function RESTORE() {
    local CNTR=${1,,} FILE=${ARCHIVED[${CNTR}]}
    if [ -z "$FILE" ] ; then return 0 ; fi
    STOP_CONTAINER ${CNTR}
    Z=$(${SUDO:-sudo} file -z ${FILE})
    if ! echo "$Z" | grep -q "POSIX tar"                 # wonder how this can be generalized
    then
        MESSAGE ERR "Container archive file $FILE" "format not supported"
        return 1
    fi
    if ! ${SUDO:-sudo} tar --directory="${DOCKERS[${CNTR},HOME]}" ${DEBUG/*/-tv} -xf $FILE
    then
        MESSAGE ERR "Unable to retrieve archived file $FILE for container $CNTR. Restart container."
        ${SUDO}docker restart $CNTR >/dev/null
        return 1
    else
        ${SUDO}docker rm ${CNTR} >/dev/null
    fi
    MESSAGE WARNING "Installed archived or config file $FILE for container ${CNTR}."
    return 0
}
                   
# ############################################################
# ##############   ADD CONTAINER container_name  #############
# ############################################################
# upload, install or update image and startup the container to run as deamon. ARG: name
function ADD_CONTAINER(){
    local CNTR="$1"
    declare -i STATUS=0
    case ${CNTR} in
    mqtt5)
        if pgrep mosquitto >/dev/null && LISTENING "${SERVICES[mosquitto,PORT]:-1883}"
        then
            MESSAGE WARNING "MQTT 'mosquitto' service is already active on port ${SERVICES[mosquitto,PORT]:-1883}."
            LOGGER ERR "'${CNTR}' port ${SERVICES[mosquitto,PORT]:-1883} busy"
            return 1
        fi
    ;;
    esac
    UPDATE_SYSTEM                                        # make sure OS system is up to date

    # check if image is installed. If not install/pull it from repository 
    INSTALL_IMAGE "${CNTR}"
    case $? in
     6)
         ${SUDO:-sudo} rm -f ${DOCKERS[$CNTR,HOME]}/compose.yaml  # remove generated yaml config
         if [ -s ${DOCKERS[$CNTR,HOME]}/setup.sh ]
         then
             if ! bash ${DOCKERS[$CNTR,HOME]}/setup.sh
             then
                 MESSAGE ERR "Failed to restart updated conrainer ${CNTR}."
                 return 1
             fi
             MESSAGE NOTICE "Container image '${CNTR}' is updated and restarted."
             LOGGER NOTICE "Updated and restarted docker container ${CNTR}."
             return 0
         fi
         # TO DO: check if container config needs to be changed
     ;;
     5)
         MESSAGE ERR "Not enough disk space for container '${CNTR}'" "Skipped"
         return 1
     ;;
     4)
         MESSAGE ERR "Invalid container '${CNTR}' image"
         return 1
     ;;
     3)
         MESSAGE SKIPPED "Pull image container '${CNTR}' failure" "Skipped"
         return 1
     ;;
     2)
         MESSAGE INFO "Container image '${CNTR}' is up to date, but not active.."
         INSTALLED[$CNTR]+="\n${Green}Updated${Reset} docker container ${Black}$CNTR${Reset}"
         if systemctl --quiet is-active docker              # just restart container
         then
             if ${SUDO}docker ps --format '{{.Names}}' | grep -q "${CNTR}"
             then
                 MESSAGE INFO "Restart docker container ${CNTR}."
                 if ! ${SUDO}docker restart "${CNTR}" >/dev/null
                 then
                     MESSAGE ERR "Failed to restart updated container ${CNTR}."
                     return $?
                 fi   
             fi
         fi
         ${SUDO}docker restart "${CNTR}" >/dev/null
         # TO DO: check if container config needs to be changed
     ;;
     1)
         MESSAGE INFO "Container image '${CNTR}' is up to date."
         return 0
         # TO DO: check if container config needs to be changed
     ;;
     *)
         ${SUDO:-sudo} rm -f ${DOCKERS[$CNTR,HOME]}/compose.yaml  # remove generated yaml config
         MESSAGE INFO "Installed container image ${DOCKERS[${CNTR},IMAGE]} for '${CNTR}'."
     ;;
    esac

    # docker image has been imported, updated to latest, not running yet
    if ! ${SUDO}docker ps --format "{{.Names}}" | grep -q "${CNTR}"
    then                      # docker image is new or stopped, check user and group id's
        if [ -n "${DOCKERS[${CNTR},USER]}" ]
        then                                     # check if system user exists
            CREATE_USER "${DOCKERS[${CNTR},USER]}" "${CNTR}"
        fi
        local ITEM GRP
        if [ -n "${DOCKERS[${CNTR},USER]/:*/}" ] # get device group owner dialout (20)
        then
             if [ "${DOCKERS[${CNTR},USER]/*:/}" = dialout ]
             then
                 GRP=":${DOCKERS[${CNTR},USER]/*:/}"
             else
                 GRP=":${DOCKERS[${CNTR},USER]/*:/}"
             fi
        fi
        for ITEM in ${DOCKERS[${CNTR},DATA]}     # check and correct data directories ownerships
        do
            ITEM=${ITEM/:*/} ; ITEM=${DOCKERS[${CNTR},HOME]}${ITEM/\/*\//\/}
            if ! [ -d "${ITEM}" ]
            then
                if ! SET_DIRECTORY "${ITEM}" ${DOCKERS[${CNTR},USER]/:*/}
                then
                    MESSAGE ERR "Unable to create and user ownership container directory '${ITEM}'."
                else
                    MESSAGE INFO "Creating directory '${ITEM}' for container ${CNTR} with userid '$(echo ${DOCKERS[${CNTR},USER]:-root} | sed 's/:.*//')'."
                fi
            fi
        done
        if [ -n "${DOCKERS[$CNTR},AFTER]}" ]     # notify info after configuration
        then
            MESSAGE NOTICE "Some hints after installation:${DOCKERS[$CNTR,AFTER]}."
        fi
    fi

    # check if internet port is not used by others
    local PRT PRTS=""
    for PRT in $( echo "${DOCKERS[${CNTR},PORT]}" | grep ':' | sed -e 's/--publish//' -e 's/=//' -e 's/:.*//' -e 's/ /\n/g' | sort | uniq)
    do
        PRT=${PRT/:*/}
        # in case someone else is using the web port
        if LISTENING "${PRT}"
        then
            if [ -z "${ARCHIVED[${CNTR}]}" ]     # container needs to be restored
            then
                if ! ${SUDO}docker ps --filter "name=${CNTR}" --format 'table {{.Ports}}' | grep -q ":$PRT"
                then
                     MESSAGE ERR "Some other process is listening on port '${PRT}'!"
                     return 1
                fi
                if ! ${SUDO}docker restart "${CNTR}" &>/dev/null
                then
                    MESSAGE ERR "Failed to restart docker container '$CNTR'."
                    return 1
                fi
                MESSAGE INFO "Restarted the docker container '${CNTR}'."
                LOGGER STATUS "Restarted container '${CNTR}'"
                return 0
            fi
        fi
        PRTS+=" $PRT"
    done
    if GET_ARCHIVED && [ -n "${ARCHIVED[${CNTR}]}" ] # restore archived local container data
    then
        RESTORE ${CNTR}
    fi

    # configure zigbee2mqtt configuration.yaml for operational container and webGUI
    if ! CONFIG_CHECK ${CNTR:-None}
    then
        MESSAGE WARNING "Cannot run docker container '$CNTR'.\nSkip to run container."
        return 1
    fi

    # inform user about effective user of the container
    if [ -n "${DOCKERS[${CNTR},USER]/:*/}" ]   # ownership problems? See zigbee2mqtt dongle notes!
    then
         MESSAGE NOTICE "Container '$CNTR' uses user $(groups ${DOCKERS[${CNTR},USER]/:*/} | sed -e 's/:/and is member of groups/' -e 's/ users//')."
    else
         MESSAGE NOTICE "Container '${CNTR}' will run as user '${DOCKERS[${CNTR},USER]:-anonymous}'."
    fi

    # generate CLI command to start docker containter
    cat >${TMP_DIR}/run_command <<EOF
#!/bin/bash
# create a new docker container ${CNTR}
# created from script ${SCRIPT} on $(date +%Y-%m-%dT%H:%M) by $USER
# Use envirionment variable DEBUG=log to run in interactive logging modus. Default: detached.
echo "Use environment variable DEBUG=bash to run ${CNTR} in interactive modus." 1>&2
DEBUG=\$DEBUG       # for logging and bash interactive modus.
if grep -q -P "^docker:.*[:,]$USER(,.*)*$" /etc/group ; then SUDO= ; else SUDO="sudo " ; fi
if \${SUDO}docker ps --all --format 'table {{.Names}}' | grep -q ${CNTR}
then
    echo "Container ${CNTR} is already available! Container is stopped and removed." 1>&2
    \${SUDO}docker stop ${CNTR} &>/dev/null # if running stop it
    \${SUDO}docker rm ${CNTR} &>/dev/null
fi
# Run container '${CNTR}' command:"  or use docker compose.yaml file
function generateYAML() {
    [ -s "${DOCKERS[$CNTR,HOME]}/compose.yaml"  ] && return 0
    sleep 1
    if ${SUDO}docker compose alpha generate ${CNTR} 2>/dev/null >${DOCKERS[$CNTR,HOME]}/compose.yaml
    then
        # set listening IP address:port to any IPV4
        sed -i \
                -e "/host_ip:/s/invalid IP/0.0.0.0/" \
                -e "/${CNTR}:/s//&\\\\n    container_name: ${CNTR}/" \
                ${DOCKERS[$CNTR,HOME]}/compose.yaml
        echo "Created docker (experimental) compose file: ${DOCKERS[$CNTR,HOME]}/compose.yaml" >&2
    else return 1
    fi
}

if [ -s "${DOCKERS[$CNTR,HOME]}/compose.yaml" ]
then
    MODUS=--detach=true
    if [ -n "\$DEBUG" ]
    then
        MODUS=--detach=false
        echo "Run container $CNTR in interactive/attached modus via via 'docker compose'."
    else
        echo "Run container $CNTR in detached modus via CLI 'docker compose'."
    fi
    ${CNTR^^}_SERVER_ENABLED=true \${SUDO}docker compose -f ${DOCKERS[$CNTR,HOME]}/compose.yaml up \$MODUS
else
    # docker will be run default deamonized with: run --detach and --restart arguments:
    MODUS="--detach --restart=unless-stopped"
    if [ -n "\$DEBUG" ]
    then
        MODUS="--interactive --tty"
        echo "Run container $CNTR in interactive/attached \$DEBUG modus via CLI 'docker run'."
    else
        echo "Running container $CNTR in detached modus via CLI 'docker run'."
    fi
    \${SUDO} docker run \$MODUS \\
EOF
    # collect  and add docker run command options
    # last line run cmd is image?
    CMD_RUN_CNTR ${CNTR}  | awk '{ printf("    %s \\\n",$0);}' >>${TMP_DIR}/run_command
    cat >>${TMP_DIR}/run_command <<EOF
    \${DEBUG/log*/}
fi
if ! generateYAML
then echo "Unable to generate compose.yaml config file" >&2
fi
EOF

    # START the docker container
    if ${SUDO}docker ps --all --format 'table {{.Names}}' | grep -q ${CNTR}
    then                                       # if container is available, remove it
        MESSAGE NOTICE "Container ${CNTR} is already available! Container is stopped and removed."
    fi

    # how to check running container? e.g.
    # docker run -it --entrypoint /bin/sh --device /dev/ttyACM0 koenkk/zigbee2mqtt -c "ls -halt /dev/ttyACM0"
    # or run the run arguments without detaich and restart option.
    # Alternative run docker exec -i conatainer_name on running container.

    if ! ${SUDO}bash ${DEBUG/[0-9a-zA-Z]*/-x} $TMP_DIR/run_command >/dev/null 2>>$VERBOSE
    then
         MESSAGE ERR "Failed to start running '$CNTR' container"
         MESSAGE NOTICE "Try 'docker stop $CNTR', 'docker rm $CNTR' to clean up.
   CLI logging for cause: try setup.sh script in $CNTR home directory
       with run options: --interactive --tty
       without run options: --detach and --restart. Delete compose.yaml file.
       And stop/remove the container (docker rm ${CNTR}).
    Or clean up with 'sh $SCRIPT purge ${CNTR}'."
         rm -f $TMP_DIR/run_command
         STATUS+=1
    else
        MESSAGE INFO "Created docker container ${CNTR} setup.sh CLI in directory DOCKERS[$CNTR,HOME]."
        MESSAGE INFO "Created docker (experimental) compose file: DOCKERS[$CNTR,HOME]/compose.yaml"
        for PRT in $PTRS                        # exported ports remotely available?
        do
            if [ -n "$PRT" ] && ! LISTENING "$PRT" REMOTE 
            then
                MESSAGE NOTICE "Container $CNTR seems not yet to listen to remote connections on port $PRT."
                STATUS+=1
            fi
        done
        chmod ug+x ${TMP_DIR}/run_command
        ${SUDO:-sudo} mv --force ${TMP_DIR}/run_command ${DOCKERS[$CNTR,HOME]}/setup.sh
        ${SUDO:-sudo} chown root:docker ${DOCKERS[$CNTR,HOME]}/setup.sh
        MESSAGE DEBUG "Run container '${CNTR}' CLI command: ${DOCKERS[$CNTR,HOME]}/setup.sh"
    fi
    rm -f $TMP_DIR/run_command

    MESSAGE NOTICE "Created and running docker container ${Blue}$CNTR${Reset}."
    MESSAGE NOTICE "Exported ports:${Blue}${PRTS:- None}${Reset}."
    PRT=${DOCKERS[$CNTR,USER]/:/, GUID }
    if echo "${DOCKERS[$CNTR,OPTIONS]}" | grep -q 'privileged'
    then
        PRT="super user ${Red}root${Reset}"
    fi
    MESSAGE NOTICE "Container runs with effective user: ${PRT:-${Blue}anonymous${Reset}}."
    if (( $STATUS == 0 ))
    then
        INSTALLED[${CNTR}]+="\n${Green}Installed${Reset} container ${Black}$CNTR${Reset}\n effective user ${Italic}${PRT:-anonymous}${Reset},\n homedirectory ${DOCKERS[$CNTR,HOME]},\n port(s): ${Italic}${PRTS:-None}${Reset}."
        LOGGER NOTICE "Docker container '${CNTR}' successfully installed and started."
    else
        INSTALLED[${CNTR}]+="\n${Red}Failed${Reset} to install container ${Italic}$CNTR${Reset}."
        LOGGER ERR "Failed to install and run docker container '${CNTR}'."
    fi
    return $STATUS
}

# ############################################################
# ************* PURGE container or service *******************
# ************************************************************
# check if docker is installed and running
# remove container and image from the system and eventualy docker
function PURGE_APP(){
    local TYPE=$1 ONE SRVRS CNTRS ; shift
    for ONE in $@
    do
        case "${ONE,,}" in
        all)                                        # all supported
             PURGE_APP $TYPE $(echo ${!DOCKERS[@]} | sed 's/,[A-Z][A-Z]*//g' | \
                awk '{ for(i=1;i<=NF;i++){print $i};}' | sort | uniq )
             PURGE_APP $TYPE mosquitto docker
             return $?
        ;;
        default*)                                   # defaults for HAS
             PURGE_APP $TYPE ${DEFAULTS,,}
        ;;
        docker|mosquitto)                           # system OS service
            SRVRS+=" ${ONE,,}"
        ;;
        *)                                          # docker container
            CNTRS+=" ${ONE,,}"
        ;;
        esac
    done

    if [ -n "$CNTRS" ] && ! pgrep -u root dockerd >/dev/null # docker deamon should be alive
    then
        MESSAGE EMERG "Docker service deamon is not alive!" # exit 1
    else
        for ONE in $CNTRS
        do
            if REMOVE_IMAGE "${ONE,,}"
            then
                MESSAGE WARNING "Docker '$ONE' container and image are purged!"
                if [ $TYPE = delete ] ; then DELETE_CONTAINER "{ONE,,}" ; fi
            fi
        done
    fi
    # no containers left purge docker installation
    if [ -n "$SRVRS" ]
    then
        for ONE in $SRVRS
        do
            if [ ${ONE} = docker ]
            then
                #${SUDO}docker system prune -a       # clear all stopped docker images
                if echo $(${SUDO}docker ps --format '{{.ID}}' 2>/dev/null) | grep -q '[a-f0-9]' 
                then
                    MESSAGE EMERG "Purge first all docker images on this system!" # exit 1
                else
                    ${SUDO:-sudo} delgroup --quiet docker
                fi
            fi
            MESSAGE NOTICE "Stop and purge service '$ONE' from this system."
            ${SUDO:-sudo} systemctl --quiet disable ${ONE,,}
            ${SUDO:-sudo} systemctl --quiet stop ${ONE,,}
            if ! ${SUDO:-sudo} apt purge ${ONE,,} &>/dev/null
            then
                MESSAGE ERR "Apt failed to purge ${ONE,,}."
            fi
            if [ -n "${DOCKERS[$ONE,USER]/:*/}" ] && grep -q "${DOCKERS[$ONE,USER]/:*/}:" /etc/passwd
            then
                MESSAGE NOTICE "Remove user:group ${DOCKERS[$CNTR,USER]} home and local data from system."
                ${SUDO:-sudo} deluser --quiet --logmsglevel info --remove-home ${DOCKERS[$CNTR,USER]/:*/}
            fi
        done
    fi
    return $?
}

# check if dependant container or service is available, if not add them
function ADD_ITEM() {
   local rts=1 ITEM=${1,,} TYPE SRV
   # check if ITEM is listening on a port on the local network
   case ${ITEM} in
     mosquitto|mqtt5)
           MQTT_HOST=localhost                        # MQTT is serviced from this host
           ;;
     mqtt)                                            # MQTT mosquitto service is preferred
           MESSAGE INFO "Start to search for MQTT service on local network."
           [ -z "$MQTT_HOST" ] && SRV=$(SEARCH::service MQTT) || SRV=$MQTT_HOST
           if [ -n "$SRV" ]
           then
               MESSAGE INFO "Found MQTT port service available on host ${SRV}."
               MQTT_HOST=${SRV}
               return 0                               # port is serviced
           else
               MQTT_HOST=localhost
               ADD_ITEM mosquitto                     # dflt MQTT service
               return $?
           fi
           ;;
   esac
   if [ -n "$2" ] ; then TYPE=" (e.g. $2 depends on it)" ; fi
   if echo ${CONTAINERS} ${DEAMONS} | grep -q "^${ITEM}$" ; then return 0 ; fi  # already added
   # is it a supported docker container?
   if echo ${!DOCKERS[@]} | \
           awk '{for(i=1;i <= NF;i++){sub(",[A-Z]*","",$i); print $i;}}' | sort | uniq | \
           grep -q "^${ITEM}$"
   then
       if ! systemctl --quiet is-active docker         # docker installed and running?
       then
           ADD_ITEM docker ${ITEM}
       else   
           if ${SUDO}docker ps --format '{{.Names}}' | grep -q "${ITEM}"
           then
               MESSAGE DEBUG "Docker container ${ITEM}${TYPE} is ${Black}already installed and running${Reset}."
               if [ -n "$TYPE" ] ; then return 0 ; fi
           elif ! ${SUDO}docker inspect "${DOCKERS[${ITEM},IMAGE]:-None}" 2>&1 >/dev/null | grep -q 'no such object:'
           then
               MESSAGE NOTICE "Docker container ${ITEM}${TYPE} ${Black}image is installed${Reset} but ${Red}not active${Reset}."
               if [ -n "$TYPE" ] ; then return 0 ; fi
           fi
       fi
       if ! echo $CONTAINERS | grep -q ${ITEM}
       then
           MESSAGE INFO "Adding for docker: container '${ITEM}'${TYPE}."
           CONTAINERS+="
${ITEM}"
           ADD_DEPENDANT "${ITEM}"
       fi
       rts=
   fi
   # is it a supported system service?
   if echo ${!SERVICES[@]} | \
           awk '{for(i=1;i <= NF;i++){sub(",[A-Z]*","",$i); print $i;}}' | sort | uniq | \
           grep -q "^${ITEM}$"
   then
       if systemctl --quiet is-active ${ITEM}
       then
           MESSAGE DEBUG "System service ${ITEM}${TYPE} is already installed and running. Skipped."
           return 0                                    # already installed  running
       fi
       if ! echo ${DEAMONS} | grep -q ${ITEM}
       then
           MESSAGE INFO "Adding for OS system: '${ITEM}'${TYPE}."
           if [ ${ITEM,,} = upgrade ] ; then DEAMONS="upgrade
                   $DEAMONS"
           else DEAMONS+="
                   ${ITEM}"
           fi
           ADD_DEPENDANT "${ITEM}"
       fi
       rts=
   fi
   if [ -n "$rts" ]
   then
       MESSAGE WARNING "Container or system service '$1' is not configured. Skipped."
       return 1
   fi
   return 0
}

# add ons after std installation of a docker container
function ADD_CNTRcustom() {
    local CNTR=${1,,} ; declare -i RTS=0
    function ADDons() {                # install all custom for a container
        local cntr=$1 custom=$2 one notice ; declare -i rts=0 RTS=0
        for one in $custom
        do
            rts=0
            notice="Installed addon '$one' for container '$cntr'"
            case ${cntr}_${one} in
            homeassistant_HACS)        # homeassistant addon HACS
                # HACS is from 2026.11 build in
                if [ -d ${DOCKERS[$cntr,HOME]}/config/custom_components/hacs/repositories ]
                then
                   notice "HACS is already installed. Skip addon installation"
                   MESSAGE WARN "${notice}."
                    continue
                fi
                if ${SUDO}docker stop homeassistant &>/dev/null
                then
                    pushd ${DOCKERS[$cntr,HOME]}/config >/dev/null
                    BAR::START "${cntr} ${one}" 10
                    if wget -O ${TMP_DIR}/CNTNRcustom --quiet --show-progress https://raw.githubusercontent.com/hacs/get/main/get
                    then
                        # this is insecure when user is root
                        if ${SUDO:-sudo} \
                          sudo -u ${DOCKERS[homeassistant,USER]:-nobody} bash ${TMP_DIR}/CNTNRcustom 2>/dev/null | \
                          tee -a ${TMP_DIR}/custom | (grep -P '^(INFO|ERR|WARN)' || true)
                        then
                            MESSAGE OK "$notice"
                            INSTALLED[$cntr]+="\n${INSTALLED[$cntr]/%./.\\n}${notice}."
                        else
                            ERRORS custom
                            rts=1
                        fi
                    else
                        ERRORS CNTNRcustom
                        MESSAGE ERR "Unable to stop $cnr."
                        rts=1
                    fi
                    BAR::STOP
                    popd >/dev/null
                    if (( rts > 0 ))
                    then  LOGGER ERR "Failed ${notice/Installed/installing}."
                    else  LOGGER NOTICE "${notice}."
                    fi
                    rm -f ${TMP_DIR}/{custom,CNTNRcustom}
                else break
                fi
                ${SUDO}docker restart homeassistant 2>/dev/null
            ;;
            esac
            RTS+=$rts
        done
        if (( $RTS > 0 ))
        then
            MESSAGE ERR "${rts} errors installing '${custom// /, }' for container '$cntr'." 
        fi
        return $RTS
    }

    if [ -z "$1" ] || ! ${SUDO}docker ps | grep -q "${CNTR}"
    then
        MESSAGE ERR "Docker container '$CNTR' is not running. Failure."
        return 1
    fi
    case "$CNTR" in
        homeassistant)
           if [ -n "${DOCKERS[$CNTR,CUSTOM]}" ]
           then
               ADDons "$CNTR" "${DOCKERS[$CNTR,CUSTOM]}"
               (( $? > 0 )) && \
                  MESSAGE WARN "Failed to install $CNTR add ons (${DOCKERS[$CNTR,CUSTOM]// /, })." && \
                  RTS+=1
           fi
        ;;
    esac
    return $RTS
}

# add containers or services of which the install (ARG) depends
function ADD_DEPENDANT() {
    local CHK
    for CHK in ${DOCKERS[$1,DEP]} ${SERVICES[$1,DEP]}
    do
        ADD_ITEM "$CHK" ${1,,}
    done
}

# ***************** end of routines ****************************
# **************************************************************

# ############################# MAIN ###########################
if [ -z "$1" ]   # no action, publish help info
then
    if TTY ; then HELP | more ; else HELP ; fi
    exit 0
fi

# *************** handle command line options ******************
# get command line options -help, -debug,  --level={all,info,notice,quiet,..}
while true
do                                              # handle options
    if [ -z "$1" ] || [ "${1/#-*[hH]*/help}" = "help" ]
    then
        shift
        if TTY ; then HELP $@ | more ; else HELP $@ ; fi
        exit 0
    elif [ "${1/#-*[dD][eE][Bb][uU]*/debug}" = "debug" ]
    then
        shift
        MSG=DEBUG ; NOPROGRESS=yes              # message level to all
        set -x                                  # show statements executed by script
    elif [ "${1/#-*[lL][eE][vV]*/level}" = "level" ]
    then
        MSG=${1/*=/} ; MSG=${MSG^^}
        if [ -z "${LEVEL[$MSG]}" ]
        then
            echo "Unknown level: $MSG" >/dev/stderr
            exit 1
        fi
        shift
    elif [ "${1/#-*[[Nn][oO][pP]*/noprogress}" = noprogress ]
    then  NOPROGRESS=yes ; shift
    else
        break
    fi
done
! [ ${MSG^^} = 'NOTICE' ] && \
        echo -e "Bash script ${SCRIPT} is using log level: ${Blue}${MSG^^}${Reset}." >${VERBOSE}

# collect list of containers and services to manipulate
LOGGER NOTICE "Logging: system $(hostname), bash script$SCRIPT ${VERSION/_/ dd }"

# check if first arg is defining operational modus
while [ -n "${1}" ]
do                                             # maintenance actions
    case "${1,,}" in
	#*(-)noupdate*(s)|*(-)noupgrade)    # do not update/upgrade OS system
	noupdate|--noupdate|noupgrade|--noupgrade) # do not update/upgrade OS system
            APT_UPGRADE_CNT="0:0:0:0" ; shift
        ;;
        purge|delete)                          # purge/delete containers and services
            T="${1,,}" ; shift
            while [ -n "${1,,}" ]
            do
                if [ -n "${1,,}" ]
                then 
                    if ! PURGE_APP ${T} "${1,,}" ; then exit 1 ; fi
                    shift
                fi
            done
            CURSOR_POS CURSOR                   # save cursor position for restore
            exit 0
        ;;
        dump|archive)          # create a tar archive of local container data
            shift
            if [ "${1,,}" = all ] ; then T=$(ls ${DOCKERDIR}/ 2>/dev/null) ; else T="$@" ; fi
            for F in ${T}
            do
                if [ -n "${F}" ]
                then
                    if ! ARCHIVE ${F}
                    then
                         MESSAGE FAIL "Failed to archive data of ${F} container(s)."
                         exit 1
                    else
                         MESSAGE OK "$1 local data of container ${F}"
                    fi
                 fi
            done
            CURSOR_POS CURSOR                   # save cursor position for restore
            exit 0
        ;;
        restore)                                # restore local container data
            shift
            if [ "${1,,}" = all ] ; then T=$(ls ${DOCKERDIR}/ 2>/dev/null) ; else T=$@ ; fi
            GET_ARCHIVED
            for F in ${T}
            do
                if [ -n "${F}" ]
                then
                     if ! RESTORE "${F}"
                     then
                         MESSAGE ERR "Unable to find backup data file or not supported container ${F}. Skipped."
                     else                       # and install/update container
                         #ADD_ITEM ${F}         # TO DO: need to review this statement !
                         MESSAGE OK "Restored local data for container $F"
                     fi
                fi
            done
            CURSOR_POS CURSOR                   # save cursor position for restore
            exit $?
        ;;
        # add services, containers to be installed
        install|update)                         # add force?
            shift
        ;;
        default*)                               # install or update defaults
            # initialisation variables
            for ITEM in ${DEFAULTS}             # add defaults
            do
                ADD_ITEM ${ITEM}
            done
            shift
        ;;
        *)
            ADD_ITEM ${1,,}
            shift
        ;;
    esac
done

# ****************************** MAIN the work horse ***************************
# and now install or update the docker containers
[ -z "${DEAMONS}" ] && [ -z "${CONTAINERS}" ] && exit 0
declare -i RTS=0

[ -z "${NOPROGRESS}" ] && BAR::INIT              # set virtual window and clear display
echo >$VERBOSE

if [ -n "${DEAMONS}" ]                           # install/update first the deamons
then
    MESSAGE STATE "OS system services"
    MESSAGE NOTICE "Installing/upgrading system service(s): $(echo ${DEAMONS} | sed 's/ /, /g')."

    MESSAGE NOTICE "Check if $USER has superuser credentials."
    if ! sudo true || ! sudo --validate          # sudo passwd is pushed to cache
    then
        MESSAGE CRIT "Superuser credentials are required! Exiting."
        #exit 1
    fi

    for ITEM in ${DEAMONS}                       # ****** system service handling
    do
       if ! ADD_SERVICE "$ITEM"
       then
           MESSAGE WARNING "Install system OS service '$ITEM' is skipped."
           RTS+=1
       fi
    done

    if (( $RTS > 0 ))
    then
        MESSAGE ALERT "$RTS failures to install services. Exiting."
    fi
fi

if [ -n "${CONTAINERS}" ]                        # install/update docker containers
then
    MESSAGE STATE "Installing/upgrading docker containers"
    UPDATE_SYSTEM
    MESSAGE NOTICE "Installing/upgrading docker container(s): $(echo ${CONTAINERS} | sed 's/ /, /g')."

    MESSAGE INFO "Check if $USER has docker credentials."
    if groups | grep -q -P "\sdocker" && systemctl --quiet is-active docker
    then
        SUDO=            # docker is running and docker group is added for $USER
    elif ! sudo true || ! sudo --validate 
    then
        MESSAGE CRIT "Superuser credentials are required! Exiting."
        #exit 1
    fi

    for ITEM in ${CONTAINERS}                    # ****** docker containers handling
    do
       declare -i BEFORE AFTER
       MESSAGE STATE "Installing docker container ${Black}${ITEM}"
       CHECK_FREESPACE "${ITEM}" BEFORE
       if ! ADD_CONTAINER "${ITEM,,}"
       then
           MESSAGE WARNING "Install/update docker container '${ITEM,,}' is skipped."
           LOGGER ERR "Error: skipped docker container '${ITEM,,}'"
           RTS+=1
       else
           LOGGER OK "Docker container '${ITEM,,}' is servicing"
           CHECK_FREESPACE "${ITEM}" AFTER
           MESSAGE DEBUG "Diskspace container ${ITEM} ($(( ${DOCKERS[${ITEM},MEM]} )) Mb). Installation took $(( ${BEFORE}-${AFTER} )) Mb diskspace."
           if (( ${BEFORE} <= ${AFTER} ))
           then
               LOGGER INFO "Container install used $(( ${BEFORE}-${AFTER} )) Mb diskspace."
           fi
           unset BEFORE AFTER
           ADD_CNTRcustom $ITEM 
       fi
    done

fi

# ready, work done
MESSAGE STATE "Wrapping up"
if (( "${#INSTALLED[@]}" > 0 ))
then
    MESSAGE NOTICE "Installation overview:"
    for ITEM in ${!INSTALLED[*]}
    do
        MESSAGE NOTICE "${INSTALLED[$ITEM]}"
    done
else
    MESSAGE NOTICE "No packages to be installed or updated."
fi

if (( $RTS > 0 ))
then
    MESSAGE INFO "Unable to install/update ${RTS} of services and docker containers."
fi
#CURSOR_POS CURSOR                             # save cursor position for restore
exit $RTS
