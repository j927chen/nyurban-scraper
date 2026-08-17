#!/bin/sh
# usage:
#   sh nyurban-scraper.sh MM/DD "GYM_NAME" [COURT_NUMBER] [time]
# Examples:
#   sh nyurban-scraper.sh 11/21 'LaGuardia H.S.' 1
#   sh nyurban-scraper.sh 09/26 'Brandeis H.S.' 2 12
#   sh nyurban-scraper.sh 11/21 'Beacon HS'
set -e

DATE="$1"
GYM="$2"
COURTNUM="$3"
TIME_ARG="$4"

print_help() {
  echo "Usage: sh nyurban-scraper.sh MM/DD 'GYM_NAME' [COURT_NUMBER] [time]" >&2
  echo ""
  echo "Arguments:"
  echo "  MM/DD         Date in month/day format (e.g., 11/21)"
  echo "  GYM_NAME      Must be exactly one of:"
  echo "                  'LaGuardia H.S.'"
  echo "                  'Brandeis H.S.'"
  echo "                  'Beacon HS'"
  echo "  COURT_NUMBER  Required for 'LaGuardia H.S.' and 'Brandeis H.S.' (ignored for 'Beacon HS')."
  echo "  time          Only for 'Brandeis H.S.' (MANDATORY there). Must be 12 or 4."
  echo ""
  echo "For 'Beacon HS':"
  echo "  • Do NOT provide court number or time."
  echo "  • Fixed values: 'Advanced Intermediate' | '7:30 pm - 10:00 pm'"
  echo ""
  echo "Examples:"
  echo "  # LaGuardia — requires court number, no time"
  echo "  sh nyurban-scraper.sh 11/21 'LaGuardia H.S.' 1"
  echo ""
  echo "  # Brandeis — requires both court number and time"
  echo "  sh nyurban-scraper.sh 09/26 'Brandeis H.S.' 2 12"
  echo "  sh nyurban-scraper.sh 09/26 'Brandeis H.S.' 1 4"
  echo ""
  echo "  # Beacon — no court number or time"
  echo "  sh nyurban-scraper.sh 11/21 'Beacon HS'"
}

# ── Basic argument checks ─────────────────────────────────────────────────────
if [ -z "$DATE" ] || [ -z "$GYM" ]; then
  print_help
  exit 1
fi

# ── POST config ───────────────────────────────────────────────────────────────
AJAX_URL='https://www.nyurban.com/wp-admin/admin-ajax.php'
REFERER_URL='https://www.nyurban.com/?page_id=400&filter_id=1&gametypeid=1'
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Safari/605.1.15'

BUTTONID=""
FILTERID=""
COURT_LABEL=""
TIME_FILTER=""
COURT_MATCH_MODE=""

# ── Gym-specific logic ────────────────────────────────────────────────────────
case "$GYM" in
  "LaGuardia H.S.")
    if [ -z "$COURTNUM" ]; then
      echo "Error: COURT_NUMBER required for 'LaGuardia H.S.'." >&2
      echo ""
      print_help
      exit 1
    fi
    if [ -n "$TIME_ARG" ]; then
      echo "Error: 'time' argument not allowed for 'LaGuardia H.S.'." >&2
      exit 1
    fi
    BUTTONID="1"
    FILTERID="35"
    COURT_LABEL="Intermediate - Court $COURTNUM"
    COURT_MATCH_MODE="exact"
    ;;

  "Brandeis H.S.")
    if [ -z "$COURTNUM" ]; then
      echo "Error: COURT_NUMBER required for 'Brandeis H.S.'." >&2
      exit 1
    fi
    if [ -z "$TIME_ARG" ]; then
      echo "Error: 'time' argument is required for 'Brandeis H.S.' (must be 12 or 4)." >&2
      exit 1
    fi
    case "$TIME_ARG" in
      12) TIME_FILTER="12:00 pm - 3:30 pm" ;;
       4) TIME_FILTER="4:00 pm - 7:30 pm" ;;
       *) echo "Error: time must be 12 or 4 for 'Brandeis H.S.'." >&2; exit 1 ;;
    esac
    BUTTONID="4"
    FILTERID="18"
    COURT_LABEL="Intermediate - Court $COURTNUM"
    COURT_MATCH_MODE="exact"
    ;;

  "Beacon HS")
    if [ -n "$COURTNUM" ] || [ -n "$TIME_ARG" ]; then
      echo "Error: Do NOT provide court number or time for 'Beacon HS'." >&2
      echo ""
      print_help
      exit 1
    fi
    BUTTONID="2"
    FILTERID="34"
    COURT_LABEL="Advanced Intermediate"
    TIME_FILTER="7:30 pm - 10:00 pm"
    COURT_MATCH_MODE="beacon"
    ;;

  *)
    echo "Error: Unknown gym '$GYM'." >&2
    echo ""
    print_help
    exit 1
    ;;
esac

# ── Discord webhook ───────────────────────────────────────────────────────────
WEBHOOK_URL=""

LAST_STATUS=""

echo "Monitoring with nyurban-scraper.sh"
echo "DATE=$DATE | GYM='$GYM' | COURT='$COURT_LABEL'$( [ -n "$TIME_FILTER" ] && printf " | TIME='%s'" "$TIME_FILTER" )"
echo "Polling every 60s..."
echo "----"

while true; do
  TS="$(date '+%Y-%m-%d %H:%M:%S')"
  echo "[$TS] Checking $DATE | '$GYM' | '$COURT_LABEL'$( [ -n "$TIME_FILTER" ] && printf " | '%s'" "$TIME_FILTER" ) ..."

  HTML="$(curl -fsSL -X POST "$AJAX_URL" \
    -H 'Content-Type: application/x-www-form-urlencoded' \
    -H "Origin: https://www.nyurban.com" \
    -H "Referer: $REFERER_URL" \
    -H "User-Agent: $UA" \
    --data "action=my_open_play_contentbb&buttonid=$BUTTONID&gametypeid=1&filterid=$FILTERID")"

  RESULT="$(printf '%s' "$HTML" | DATE="$DATE" COURT_LABEL="$COURT_LABEL" TIME_FILTER="$TIME_FILTER" MODE="$COURT_MATCH_MODE" perl -0777 -e '
    use strict; use warnings;
    my $date=$ENV{DATE} or die; my $court=$ENV{COURT_LABEL} or die;
    my $mode=$ENV{MODE}||"exact"; my $time=$ENV{TIME_FILTER};
    local $/; my $s=<STDIN>; $s =~ s/\r?\n/ /g;
    my ($t,$st);
    if($mode eq "beacon"){
      my $pat=qr{
        <td[^>]*>\s*&nbsp;\s*(?:[A-Za-z]{3}\s+)?\Q$date\E\s*&nbsp;</td>\s*
        <td[^>]*>\s*&nbsp;\s*Beacon\ HS\s*&nbsp;</td>\s*
        <td[^>]*>\s*&nbsp;\s*\Q$court\E\s*&nbsp;</td>\s*
        <td[^>]*>\s*&nbsp;\s*\Q$time\E\s*&nbsp;</td>\s*
        <td[^>]*>[^<]*</td>\s*
        <td[^>]*>\s*&nbsp;\s*(?<st>[^<]*?)\s*&nbsp;
      }xis;
      if($s=~$pat){$t=$time;$st=$+{st};}
    } else {
      my $generic=qr{
        <td[^>]*>\s*&nbsp;\s*(?:[A-Za-z]{3}\s+)?\Q$date\E\s*&nbsp;</td>\s*
        <td[^>]*>[^<]*</td>\s*
        <td[^>]*>\s*&nbsp;\s*\Q$court\E\s*&nbsp;</td>\s*
        <td[^>]*>\s*&nbsp;\s*(?<t>[^<]*?)\s*&nbsp;</td>\s*
        <td[^>]*>[^<]*</td>\s*
        <td[^>]*>\s*&nbsp;\s*(?<st>[^<]*?)\s*&nbsp;
      }xis;
      my $withtime=(defined $time&&length $time)?
        qr{<td[^>]*>\s*&nbsp;\s*(?:[A-Za-z]{3}\s+)?\Q$date\E\s*&nbsp;</td>\s*
           <td[^>]*>[^<]*</td>\s*
           <td[^>]*>\s*&nbsp;\s*\Q$court\E\s*&nbsp;</td>\s*
           <td[^>]*>\s*&nbsp;\s*\Q$time\E\s*&nbsp;</td>\s*
           <td[^>]*>[^<]*</td>\s*
           <td[^>]*>\s*&nbsp;\s*(?<st>[^<]*?)\s*&nbsp;}xis:undef;
      if(defined $withtime && $s=~$withtime){$t=$time;$st=$+{st};}
      elsif($s=~$generic){$t=$+{t};$st=$+{st};}
    }
    if(defined $st){$t//= ""; $t=~s/\s+/ /g; $t=~s/^\s+|\s+$//g;
      $st=~s/\s+/ /g; $st=~s/^\s+|\s+$//g; print "$court|$t|$st";
    }else{print "NOT_FOUND|NOT_FOUND|NOT_FOUND";}
  ')"

  COURT_OUT="$(echo "$RESULT"|cut -d'|' -f1)"
  TIME_OUT="$(echo "$RESULT"|cut -d'|' -f2)"
  STATUS="$(echo "$RESULT"|cut -d'|' -f3)"

  echo "Gym:    '$GYM'"
  echo "Court:  $COURT_OUT"
  echo "Time:   $TIME_OUT"
  echo "Status: $STATUS"
  echo "----"

  if [ "$STATUS" != "NOT_FOUND" ] && [ "$STATUS" != "$LAST_STATUS" ]; then
    echo "Status changed: ${LAST_STATUS:-<none>} → $STATUS"
    echo ""
    curl -s -H "Content-Type: application/json" \
         -d "{\"content\": \"[$TS] '$GYM' | $DATE | $COURT_OUT | $TIME_OUT → $STATUS\"}" \
         "$WEBHOOK_URL" >/dev/null
    LAST_STATUS="$STATUS"
  fi

  sleep 60
done
