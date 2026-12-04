#!/bin/sh
set -eu

cd "$(CDPATH= cd "$(dirname "$0")/.." && pwd)"

usage() { printf "%s\n" "Usage: sh tools/check-access.sh [--config PATH] [--export]" "--export is eval-only: never display or log its secret values." >&2; exit 64; }
cfg="${QAGURU_CREDENTIALS:-$HOME/.config/qa-guru/credentials.yaml}"
export_mode=false
while [ "$#" -gt 0 ]; do
  case "$1" in
    --config) shift; [ "$#" -gt 0 ] || usage; cfg=$1 ;;
    --export) export_mode=true ;;
    *) usage ;;
  esac
  shift
done

case "$cfg" in
  */../*|*/..) printf "%s\n" "BLOCKED: use an absolute credentials path without .." >&2; exit 69 ;;
  /*) ;;
  *) printf "%s\n" "BLOCKED: credentials path must be absolute and outside the repository - use --config or QAGURU_CREDENTIALS." >&2; exit 69 ;;
esac
if [ -L "$cfg" ]; then printf "%s\n" "BLOCKED: use the external file itself, not a symlink." >&2; exit 69; fi
# Resolve the nearest existing directory even when init still needs to create its children.
parent=$(dirname "$cfg")
while [ ! -d "$parent" ]; do parent=$(dirname "$parent"); done
parent=$(CDPATH= cd -P "$parent" && pwd -P); root=$(pwd -P)
while [ "$parent" != / ]; do
  if [ "$parent" = "$root" ] || [ -e "$parent/.git" ]; then
    printf "%s\n" "BLOCKED: credentials path is inside the repository - choose a path outside Git worktrees." >&2; exit 69
  fi
  parent=$(dirname "$parent")
done
[ -f "$cfg" ] || { printf "%s
" "BLOCKED: $cfg missing - run sh tools/init-access-config.sh, fill the external file (see knowledge/access/contour.md)." >&2; exit 69; }
command -v awk >/dev/null 2>&1 || { printf "%s
" "BLOCKED: missing awk." >&2; exit 69; }

# val SECTION KEY - restricted YAML subset: top-level sections, one level of
# `key: value`. CRLF tolerated; quoted values keep their #, inline comments
# and surrounding single/double quotes are stripped. A <placeholder> value
# from credentials.example.yaml means unset.
val() {
  awk -v s="$1" -v k="$2" '
    { sub(/\r$/, "") }
    /^[^ \t#]/ { on = ($0 ~ "^" s ":[ \t]*(#.*)?$"); next }
    on && $0 ~ "^[ \t]+" k "[ \t]*:" {
      sub("^[ \t]+" k "[ \t]*:[ \t]*", "")
      sub(/[ \t]+$/, "")
      q = sprintf("%c", 39)
      fc = substr($0, 1, 1)
      if (fc == "\"" || fc == q) {
        sub(fc, "")
        e = index($0, fc)
        if (e) $0 = substr($0, 1, e - 1)
      } else {
        sub(/[ \t]+#.*$/, "")
        sub(/[ \t]+$/, "")
      }
      if ($0 !~ /^<.*>$/) print
      exit
    }
  ' "$cfg"
}

export_value() {
  [ -n "$2" ] || return 0
  printf 'export %s="%s"\n' "$1" "$(printf "%s" "$2" | sed 's/["\\$`]/\\&/g')"
}
exp() { export_value "$3" "$(val "$1" "$2")"; }

# enc VALUE - percent-encode every ASCII special in a credential part;
# unreserved [A-Za-z0-9._~-] stays literal, the rest cannot corrupt an
# embedded-credentials URL.
enc() {
  printf '%s' "$1" | sed -e 's/%/%25/g' -e 's/ /%20/g' -e 's/!/%21/g' -e 's/"/%22/g' -e "s/'/%27/g" -e 's/(/%28/g' -e 's/)/%29/g' -e 's/\*/%2A/g' -e 's/+/%2B/g' -e 's/,/%2C/g' -e 's/:/%3A/g' -e 's/;/%3B/g' -e 's/</%3C/g' -e 's/=/%3D/g' -e 's/>/%3E/g' -e 's/?/%3F/g' -e 's/@/%40/g' -e 's/\[/%5B/g' -e 's/\\/%5C/g' -e 's/]/%5D/g' -e 's/\^/%5E/g' -e 's/`/%60/g' -e 's/{/%7B/g' -e 's/|/%7C/g' -e 's/}/%7D/g' -e 's/#/%23/g' -e 's/&/%26/g' -e 's,/,%2F,g'
}

if [ "$export_mode" = true ]; then
  printf "%s\n" "WARNING: --export is eval-only; never display or log its secret values." >&2
  exp jenkins url JENKINS_URL
  exp jenkins username JENKINS_USER
  exp jenkins api_token JENKINS_TOKEN
  exp jenkins job JENKINS_JOB
  exp gitlab url GITLAB_URL
  exp gitlab token GITLAB_TOKEN
  exp gitlab project GITLAB_PROJECT
  exp testops url ALLURE_ENDPOINT
  exp testops api_token ALLURE_TOKEN
  exp testops project_id ALLURE_PROJECT_ID
  exp github token GH_TOKEN
  exp sonar url SONAR_HOST_URL
  exp sonar token SONAR_TOKEN
  exp grafana url GRAFANA_URL
  exp grafana token GRAFANA_TOKEN
  exp jira url JIRA_BASE_URL
  exp jira username JIRA_USER
  exp jira password JIRA_PASSWORD
  exp confluence url CONFLUENCE_BASE_URL
  exp confluence username CONFLUENCE_USER
  exp confluence password CONFLUENCE_PASSWORD
  hub=$(val selenoid hub_url); su=$(val selenoid username); st=$(val selenoid token)
  if [ -n "$hub" ] && [ -n "$su" ] && [ -n "$st" ]; then
    case "$hub" in
      *://*)
        pair="$(enc "$su"):$(enc "$st")"
        export_value SELENOID_REMOTE_URL "${hub%%://*}://$pair@${hub#*://}"
        wsh=${hub#*://}; wsh=${wsh%%/*}
        case "${hub%%://*}" in http|ws) wssch=ws ;; *) wssch=wss ;; esac
        export_value SELENOID_WS_URL "$wssch://$pair@$wsh/playwright/chrome" ;;
      *) printf "%s\n" "NOTE selenoid - selenoid.hub_url needs a scheme (https://...); SELENOID_* not exported" >&2 ;;
    esac
  elif [ -n "$hub$su$st" ]; then
    printf "%s\n" "NOTE selenoid - incomplete selenoid.* in $cfg; SELENOID_* not exported" >&2
  fi
  exit 0
fi

command -v curl >/dev/null 2>&1 || { printf "%s\n" "BLOCKED: missing curl." >&2; exit 69; }

pass=0; fail=0; skip=0
ok() { pass=$((pass + 1)); printf "PASS %s\n" "$1"; }
bad() { fail=$((fail + 1)); printf "FAIL %s - %s\n" "$1" "$2"; }
off() { skip=$((skip + 1)); printf "SKIP %s - %s\n" "$1" "$2"; }

# hcode URL... - HTTP status through curl; credentialed calls take their
# config on stdin, so secrets never reach argv, files or stdout.
hcode() { curl -q -sS -m 10 -o /dev/null -w '%{http_code}' "$@" || true; }
curl_option() {
  printf '%s = "%s"\n' "$1" "$(printf "%s" "$2" | sed 's/["\\]/\\&/g')"
}

aurl=$(val auth url); realm=$(val auth realm)
if [ -n "$aurl" ]; then
  code=$(hcode "${aurl%/}/realms/$realm/.well-known/openid-configuration")
  [ "$code" = 200 ] && ok sso || bad sso "HTTP $code - check auth.url / auth.realm"
fi

jurl=$(val jenkins url); ju=$(val jenkins username); jt=$(val jenkins api_token)
if [ -n "$jurl" ] && [ -n "$ju" ] && [ -n "$jt" ]; then
  code=$(curl_option user "$ju:$jt" | hcode -K - "${jurl%/}/api/json")
  [ "$code" = 200 ] && ok jenkins || bad jenkins "HTTP $code - API token from ${jurl%/}/me/configure"
elif [ -n "$jurl$ju$jt" ]; then bad jenkins "incomplete jenkins.* in $cfg"; fi

hub=$(val selenoid hub_url); su=$(val selenoid username); st=$(val selenoid token)
if [ -n "$hub" ] && [ -n "$su" ] && [ -n "$st" ]; then
  anon=$(hcode "${hub%/}/status")
  auth=$(curl_option user "$su:$st" | hcode -K - "${hub%/}/status")
  case "$anon:$auth" in
    *:200)
      ok selenoid
      if [ "$anon" = 200 ]; then
        printf "%s\n" "NOTE selenoid - /status is not gated; token acceptance NOT_VERIFIED"
      fi ;;
    *:401|*:403) bad selenoid "HTTP $auth - set selenoidToken in the SSO account console" ;;
    *) bad selenoid "HTTP $auth - hub unreachable or misconfigured" ;;
  esac
elif [ -n "$hub$su$st" ]; then bad selenoid "incomplete selenoid.* in $cfg"; fi

gurl=$(val gitlab url); gt=$(val gitlab token)
if [ -n "$gurl" ] && [ -n "$gt" ]; then
  body=$(curl_option header "PRIVATE-TOKEN: $gt" | curl -q -fsS -m 10 -K - "${gurl%/}/api/v4/user" || true)
  login=$(printf "%s" "$body" | sed -n 's/.*"username": *"\([^"]*\)".*/\1/p')
  [ -n "$login" ] && ok "gitlab ($login)" || bad gitlab "token rejected - PAT needs api scope"
elif [ -n "$gurl$gt" ]; then bad gitlab "incomplete gitlab.* in $cfg"; fi

turl=$(val testops url); tt=$(val testops api_token); tp=$(val testops project_id)
if [ -n "$turl" ] && [ -n "$tt" ] && [ -n "$tp" ]; then
  body=$(curl_option data "grant_type=apitoken&scope=openid&token=$(enc "$tt")" | curl -q -fsS -m 10 -K - "${turl%/}/api/uaa/oauth/token" || true)
  jwt=$(printf "%s" "$body" | sed -n 's/.*"access_token": *"\([^"]*\)".*/\1/p')
  if [ -n "$jwt" ]; then
    code=$(curl_option header "Authorization: Bearer $jwt" | hcode -K - "${turl%/}/api/rs/launch?projectId=$tp&size=1")
    [ "$code" = 200 ] && ok testops || bad testops "token ok, launch API HTTP $code - check testops.project_id"
  else
    bad testops "no access_token - API token from profile - API tokens"
  fi
elif [ -n "$turl$tt$tp" ]; then bad testops "need testops.url, api_token (profile) and project_id (assigned project)"; fi

ght=$(val github token)
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  ok "github (gh)"
elif [ -n "$ght" ]; then
  body=$(curl_option header "Authorization: Bearer $ght" | curl -q -fsS -m 10 -K - https://api.github.com/user || true)
  login=$(printf "%s" "$body" | sed -n 's/.*"login": *"\([^"]*\)".*/\1/p')
  [ -n "$login" ] && ok "github ($login)" || bad github "token rejected - check PAT"
else
  off github "no gh session and no github.token - gh auth login or PAT"
fi

# An HTTP 200 can be a login page, valid:false or an anonymous identity.
# Check the status and JSON together; never print the response or follow SSO redirects.
json_probe() {
  reply=$(curl -q -s -m 10 -K - -w '\n%{http_code}' "$1") || return 1
  printf "%s" "$reply" | python3 -I -c '
import json, sys
body, _, status = sys.stdin.buffer.read().rpartition(b"\n")
if status != b"200": sys.exit(1)
try: data = json.loads(body)
except ValueError: sys.exit(1)
field, expected = sys.argv[1:]
if field == "valid": ok = isinstance(data, dict) and data.get("valid") is True
elif field == "folders": ok = isinstance(data, list)
else: ok = isinstance(data, dict) and data.get(field) == expected and data.get("type") != "anonymous"
sys.exit(0 if ok else 1)' "$2" "$3"
}

for svc in sonar grafana jira confluence; do
  url=$(val "$svc" url); expected=
  case "$svc" in
    sonar) endpoint=/api/authentication/validate; field=valid; hint="Sonar token from My Account > Security" ;;
    grafana) endpoint=/api/folders; field=folders; hint="optional service-account token from the Grafana operator; browser SSO needs no token" ;;
    jira|confluence)
      hint="use the separately issued machine password only if Basic is allowed; never the SSO password"
      if [ "$svc" = jira ]; then endpoint=/rest/api/2/myself; field=name; else endpoint=/rest/api/user/current; field=username; fi ;;
  esac
  case "$svc" in
    sonar|grafana)
      token=$(val "$svc" token)
      if [ -z "$token" ]; then off "$svc" "$hint"; continue; fi
      option=header; credential="Authorization: Bearer $token" ;;
    jira|confluence)
      expected=$(val "$svc" username); pw=$(val "$svc" password)
      if [ -z "$expected$pw" ]; then off "$svc" "no machine credentials configured"; continue; fi
      if [ -z "$expected" ] || [ -z "$pw" ]; then bad "$svc" "incomplete $svc.username/password - $hint"; continue; fi
      option=user; credential="$expected:$pw" ;;
  esac
  if [ -z "$url" ]; then bad "$svc" "missing $svc.url";
  elif ! command -v python3 >/dev/null 2>&1; then bad "$svc" "python3 is needed to verify the JSON response";
  elif curl_option "$option" "$credential" | json_probe "${url%/}$endpoint" "$field" "$expected"; then ok "$svc";
  else bad "$svc" "access not verified - $hint"; fi
done

if [ $((pass + fail + skip)) -eq 0 ]; then
  printf "%s\n" "BLOCKED: no configured services in $cfg - fill at least one section." >&2
  exit 69
fi
printf "done: PASS %s, FAIL %s, SKIP %s\n" "$pass" "$fail" "$skip"
[ "$fail" -eq 0 ]
