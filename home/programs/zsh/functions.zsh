# FUNCTIONS

function backup() {
  git add --all
  git commit --no-verify --no-gpg-sign \
    --message ":wrench: [WIP] Done for today, cya tomorrow [ci skip] :wave:" \
    --message "$(curl -s https://whatthecommit.com/index.txt)"
  git push $@
}

function mkcd() {
  mkdir -p $@
  cd $@
}

function cd!() {
  # if it was bash: cd $(dirname $_)
  local last_arg=$(fc -ln -1 | awk '{print $NF}')
  [[ -e "$last_arg" ]] && cd "${last_arg:h}"
}

function gclcd() {
  git clone --recurse-submodules $@
  cd "$(basename "$_" .git)"
}

if [[ "$OSTYPE" == linux* ]]; then
  function open() {
    xdg-open $@ &
    disown
  }
fi

function timestamp() {
  date --utc '+%Y%m%d%H%M%S'
}

function most_used_commands() {
  omz_history |
    awk '$2 != "" { count[$2]++; total++ }
      END { for (c in count) printf "%d\t%d\t%s\n", count[c], total, c }' |
    sort -nr | head -n40 |
    awk -F'\t' '{ printf "%3d   %5.2f%% %5d   %s\n", NR, $1 / $2 * 100, $1, $3 }'
}

function mark() {
  local file="$HOME/.markfile"
  [ -f $file ] || touch $file
  if grep "^$1=" $file >/dev/null; then
    sed -i -e "s:$1\=.*$:$1\=${PWD}:g" $file
    echo "entry $1 changed"
  else
    echo "$1=$PWD" >>$file
    echo "entry $1 added"
  fi
}

function goto() {
  local file="$HOME/.markfile"
  if [ $# -eq 1 ]; then
    local dest=$(grep -s "^$1=" $file | cut -d= -f2)
    # A bare `cd` would go home, as if the mark were there.
    if [ -z "$dest" ]; then
      echo "no mark named $1"
      return 1
    fi
    cd $dest
  else
    echo "no mark specified"
  fi
}

function chwd() {
  mark WORKING_DIR
  touch "$HOME/.wdfile"
}

function clwd() {
  if [[ -f "$HOME/.wdfile" ]]; then
    rm "$HOME/.wdfile"
  fi
}

function gtwd() {
  if [[ -f "$HOME/.wdfile" ]] && [ -z "$TMUX" ]; then
    goto WORKING_DIR
  fi
}

function find-file() {
  local FILE=$(fzf --preview-window=right:60% --preview='bat --color "always" {}')

  if [ ! -z $FILE ]; then
    $EDITOR $FILE
  fi
}

function send-sms() {
  curl -X POST https://textbelt.com/text \
    --data-urlencode phone="$1" \
    --data-urlencode message="$2" \
    -d key=textbelt
}

# Runs the last command again with sudo, through zsh, so its pipes and
# quotes still work.
function please() {
  sudo zsh -c "$(fc -ln -1)"
}

function weather() {
  curl 'wttr.in/~'${1:-Braga}'+'$2'?'${3:-0}
}

# Prints this machine's address on the local network: the one it reaches the
# internet from.
function show_ip() {
  if [[ "$OSTYPE" == darwin* ]]; then
    ipconfig getifaddr "$(route -n get default | awk '/interface:/ {print $2}')"
  else
    ip -4 route get 1.1.1.1 | sed -n 's/.* src \([^ ]*\).*/\1/p'
  fi
}

# Prints "latitude:longitude", guessed from this machine's public address.
# BeaconDB answers the way Mozilla's location service did until it shut down.
function get_location_gps() {
  curl -s -A get_location_gps -H 'Content-Type: application/json' -d '{}' \
    https://api.beacondb.net/v1/geolocate | jq -r '.location | "\(.lat):\(.lng)"'
}

function bwu(){
  export BW_SESSION=$(bw unlock --raw $1)
}

function grupo() {
  printf -v group_number "%03d" "$1"

  cd "/tmp/repos/2025l1g${group_number}"
}
