#!/bin/bash
# ======================================
# 東北プロコン大人の部出場向けクイズ
# Date: 2026/12/06 
# Author: Yokota Kaoru 
# (Funaoka Programming Class)
# ======================================

cls(){
  echo -e '\e[H\e[2J\c'
}

# x y  (x には画面中央寄せのための ox を足す)
cursor(){
  echo -e '\e['$2';'$(($1 + ox))'H\c'
}

# カーソルを画面の右下 (絵の外) に置く
park(){
  echo -e '\e['$win_rows';'$win_cols'H\c'
}

beep(){
  echo -e '\a\c'
}

new_screen(){
  echo -e '\e7\e[?47h\c'
}

exit_screen(){
  echo -e '\e[?47l\e8\c'
}

init_tty(){
  new_screen
  cls
}

quit_tty(){
  echo -e '\e[0m\c'
  cls
  exit_screen
}


# random

rand(){
  rand_val=$((RANDOM % 256 * ($3 - $2 + 1) / 256 + $2))
  eval $1=$rand_val
}


# program

# ./1_quiz_main.sh [問題ファイル]
#   背景は文字「▀」で描く (1文字で縦2ドット)
#   色は1677万色の中から、絵ごとに64色を選んで使う (1677万色中64色モード)
#   タイトル画面と結果画面の背景 : 2_haikei_1_titile.txt (ウィンドウ全体に描く)
#   出題中の背景                 : 2_haikei_2_mondi_0.txt ～ 2_haikei_2_mondi_9.txt のうち、
#                                  実際にあるファイルから1問ごとにランダムに選ぶ
#                                  (タイトル画面と同じくウィンドウ全体に描く)
#   絵の大きさが違うときは、ドットを間引き・水増しして合わせる
quiz_file=${1:-$(dirname "$0")/4_mondai_kotae.txt}
title_bg_file=$(dirname "$0")/2_haikei_1_titile.txt
quiz_count=3

# 画面の配置
#   ウィンドウの大きさに合わせて、背景はウィンドウ全体に描く
#   1行目の 第n問・SCORE は黒地の小さな札にして重ねる
#   下2行 (TIME・操作説明) は、中央80桁分に黒い帯を敷いて重ねる
#   問題・選択肢などは 80桁x24行 の配置を基本にして、
#     横は ox 桁ずらしてウィンドウの中央に、
#     選択肢・TIME・操作説明は dy 行ずらしてウィンドウの下端に寄せる
ox=0
dy=0

# 画面の下端から空けておく行数
#   動画にしたとき、メディアプレーヤーの再生バーに文字が隠れないようにする
#   (背景の絵は下端まで描く。文字やパネルだけを上に寄せる)
bottom_margin=7
bg_top=1
bg_rows=24
bg_cols=80

# 制限時間 7秒 = 0.25秒 x 28目盛り
meter_step=0.25
meter_per_sec=4
meter_max=28

# 枠と文字の色 (文字色の番号)
title_c='95;1'      # タイトル     : マゼンタ
score_c='96;1'      # SCORE        : シアン
badge_c='93'        # 第n問の枠    : 黄
quest_c='94'        # 問題の枠     : 青
choice_c_1='91'     # 選択肢1の枠  : 赤
choice_c_2='92'     # 選択肢2の枠  : 緑
choice_c_3='93'     # 選択肢3の枠  : 黄
dim_c='90'          # 外れた選択肢 : 灰
ok_c='92;1'         # 正解
ng_c='91;1'         # 不正解
to_c='95;1'         # 時間切れ

# 罫線文字の表示幅 (1 か 2)。起動時に端末へ問い合わせて決める
amb=2

# 問題ファイル(TSV: 問題文 正解 誤答1 誤答2)を読み込む
# 空行と # で始まる行は読み飛ばす
load_quiz(){
  quiz_total=0
  while IFS=$'\t' read -r q a w1 w2 || [ -n "$q" ]
  do
    w2=${w2%$'\r'}
    case "$q" in
      ''|'#'*)
        continue
        ;;
    esac
    if [ -z "$a" ] || [ -z "$w1" ] || [ -z "$w2" ]; then
      continue
    fi
    ((quiz_total++))
    quiz_q[$quiz_total]=$q
    quiz_a[$quiz_total]=$a
    quiz_w1[$quiz_total]=$w1
    quiz_w2[$quiz_total]=$w2
  done < "$quiz_file"
}

# 出題順をシャッフル (Fisher-Yates)
shuffle_quiz(){
  for ((i = 1; i <= quiz_total; i++)) {
    order[$i]=$i
  }
  for ((i = quiz_total; i > 1; i--)) {
    rand j 1 $i
    t=${order[$i]}
    order[$i]=${order[$j]}
    order[$j]=$t
  }
}

# 選択肢の順番をシャッフルし、正解の番号を answer に入れる
shuffle_choice(){
  choice[1]=${quiz_a[$1]}
  choice[2]=${quiz_w1[$1]}
  choice[3]=${quiz_w2[$1]}
  answer=1
  for ((i = 3; i > 1; i--)) {
    rand j 1 $i
    t=${choice[$i]}
    choice[$i]=${choice[$j]}
    choice[$j]=$t
    if ((answer == i)); then
      answer=$j
    elif ((answer == j)); then
      answer=$i
    fi
  }
}

# 先読みされたキー入力を捨てる
flush_key(){
  while IFS= read -s -n 1 -t 0.01 key
  do
    :
  done
}

# 罫線文字 (─) が何桁で表示されるか端末に問い合わせる
detect_width(){
  cursor 1 1
  echo -e '─\e[6n\c'
  if IFS='[;' read -s -d R -t 1 dw_esc dw_row dw_col; then
    if [ "$dw_col" = 2 ]; then
      amb=1
    fi
  fi
  cls
}


# 画面部品

# 色付きの枠  x y 幅 高さ 色 太線(空なら細線)
put_frame(){
  if [ "$6" ]; then
    f_tl='┏' f_tr='┓' f_bl='┗' f_br='┛' f_h='━' f_v='┃'
  else
    f_tl='┌' f_tr='┐' f_bl='└' f_br='┘' f_h='─' f_v='│'
  fi
  f_line=
  for ((k = 0; k < ($3 - amb * 2) / amb; k++)) {
    f_line=$f_line$f_h
  }
  echo -e "\e[$5m\c"
  cursor $1 $2
  echo -e "$f_tl$f_line$f_tr\c"
  for ((k = 1; k < $4 - 1; k++)) {
    cursor $1 $(($2 + k))
    echo -e "$f_v\c"
    cursor $(($1 + $3 - amb)) $(($2 + k))
    echo -e "$f_v\c"
  }
  cursor $1 $(($2 + $4 - 1))
  echo -e "$f_bl$f_line$f_br\e[0m\c"
  # 枠の内側を黒で塗って背景の絵を隠す
  f_sp=$(printf '%*s' $(($3 - amb * 2)) '')
  for ((k = 1; k < $4 - 1; k++)) {
    cursor $(($1 + amb)) $(($2 + k))
    echo -e "\e[40m$f_sp\e[0m\c"
  }
}

# 指定行の80桁分 (画面中央の帯) を黒で塗る
#   背景の絵の上に、文字を読みやすく出すための下地
clear_row(){
  cursor 1 $1
  echo -e "\e[40m$hud_sp\e[0m\c"
}

# 文字列を表示幅 $2 桁で折り返して wrap_line[1..wrap_n] に入れる
# (UTF-8 で動いていないときは折り返さない)
wrap_text(){
  wrap_n=1
  wrap_line=()
  wrap_line[1]=
  wrap_test='あ'
  if ((${#wrap_test} != 1)); then
    wrap_line[1]=$1
    return
  fi
  wrap_w=0
  for ((k = 0; k < ${#1}; k++)) {
    wrap_ch=${1:k:1}
    printf -v wrap_code '%d' "'$wrap_ch"
    if ((wrap_code < 128 || (wrap_code >= 0xFF61 && wrap_code <= 0xFF9F))); then
      wrap_cw=1
    else
      wrap_cw=2
    fi
    if ((wrap_w + wrap_cw > $2)); then
      ((wrap_n++))
      wrap_line[$wrap_n]=
      wrap_w=0
    fi
    wrap_line[$wrap_n]+=$wrap_ch
    ((wrap_w += wrap_cw))
  }
}

# SCORE (1行目の右寄り。黒地の小さな札にして、まわりは背景の絵を見せる)
#   ▀ の区切りに合わせて奇数桁から書く
put_score(){
  cursor 63 1
  printf "\e[40;${score_c}m SCORE: %3d \e[0m" $1
}

# 選択肢  番号 枠の色 文字の色 [右側に出す印]
put_choice(){
  choice_y=$((10 + dy + $1 * 3))
  put_frame 3 $choice_y 46 3 "$2"
  cursor 7 $((choice_y + 1))
  echo -e "\e[40;$2;1m$1.\e[0;40;$3m  ${choice[$1]}\e[0m\c"
  if [ "$4" ]; then
    cursor 28 $((choice_y + 1))
    echo -e "\e[40m$4\e[0m\c"
  fi
}

# 残り時間メーター ($1 = 残り目盛り数)
put_meter(){
  if (($1 > meter_max / 2)); then
    color=42
  elif (($1 > meter_max / 4)); then
    color=43
  else
    color=41
  fi
  bar=$(printf '%*s' $(($1 * 2)) '')
  space=$(printf '%*s' $(((meter_max - $1) * 2)) '')
  cursor 3 $((23 + dy))
  echo -e "\e[40mTIME \e[${color}m$bar\e[100m$space\e[0m\c"
  cursor 66 $((23 + dy))
  printf '\e[40m残り %d 秒\e[0m' $((($1 + meter_per_sec - 1) / meter_per_sec))
  park
}

put_question(){
  cls
  put_background
  # 第n問 (1行目の左寄り。黒地の小さな札)
  cursor 3 1
  echo -e "\e[40;${badge_c};1m 第 $1 問 / $quiz_count 問 \e[0m\c"
  put_score $score

  put_frame 3 3 56 5 $quest_c 1
  wrap_text "${quiz_q[$2]}" 46
  wrap_y=$((5 - wrap_n / 2))
  cursor 7 $wrap_y
  echo -e "\e[40;1mＱ.\c"
  for ((k = 1; k <= wrap_n && k <= 3; k++)) {
    cursor 11 $wrap_y
    echo -e "${wrap_line[$k]}\c"
    ((wrap_y++))
  }
  echo -e '\e[0m\c'

  for i in 1 2 3
  do
    c=choice_c_$i
    put_choice $i "${!c}" 0
  done

  clear_row $((23 + dy))
  clear_row $((24 + dy))
  cursor 3 $((24 + dy))
  echo -e '\e[40m[1]～[3] で解答    [Q] - Quit\e[0m\c'
  park
}

# 判定結果の表示 ($1 = 選んだ番号, 0 は時間切れ)
judge(){
  for i in 1 2 3
  do
    if ((i == answer)); then
      c=choice_c_$i
      put_choice $i "${!c}" 1 "\e[${ok_c}m＜＜ 正解"
    elif ((i == $1)); then
      put_choice $i $dim_c $dim_c "\e[${ng_c}m× あなたの解答"
    else
      put_choice $i $dim_c $dim_c
    fi
  done

  clear_row $((23 + dy))
  cursor 32 $((23 + dy))
  if (($1 == answer)); then
    ((score++))
    result[$no]=1
    put_score $score
    cursor 32 $((23 + dy))
    echo -e "\e[40;${ok_c}m正解！\e[0m\c"
  else
    beep
    cursor 32 $((23 + dy))
    if (($1 != 0)); then
      result[$no]=0
      echo -e "\e[40;${ng_c}m不正解…\e[0m\c"
    else
      result[$no]=2
      echo -e "\e[40;${to_c}m時間切れ！\e[0m\c"
    fi
  fi
  park
}

# 結果画面 (タイトル画面と同じ絵の上に、結果のパネルを重ねる)
put_result(){
  cls
  if [ "$title_cache" ]; then
    printf '%s' "$title_cache"
  fi

  # パネルは幅50桁x高さ13行で、ウィンドウの中央に置く
  rs_y=$(((win_rows - 13) / 2 + 1))
  put_frame 15 $rs_y 50 13 $quest_c 1

  cursor 19 $((rs_y + 2))
  echo -e "\e[40;${title_c}m結果発表\e[0;40m　　$quiz_count 問中 \e[${badge_c};1m$score\e[0;40;1m 問正解\e[0m\c"

  # 1問ごとの結果を色付きの文字で並べる
  for ((i = 1; i <= quiz_count; i++)) {
    cursor 21 $((rs_y + 3 + i))
    case ${result[$i]} in
      1) echo -e "\e[40m第 $i 問  \e[${ok_c}m正解\e[0m\c" ;;
      0) echo -e "\e[40m第 $i 問  \e[${ng_c}m不正解\e[0m\c" ;;
      *) echo -e "\e[40m第 $i 問  \e[${to_c}m時間切れ\e[0m\c" ;;
    esac
  }

  cursor 19 $((rs_y + 10))
  if ((score == quiz_count)); then
    echo -e "\e[40;${badge_c};1mパーフェクト！すばらしい！\e[0m\c"
  elif ((score * 2 >= quiz_count)); then
    echo -e "\e[40;${ok_c}mよくできました！\e[0m\c"
  else
    echo -e "\e[40;${ng_c}mもう少しがんばりましょう…\e[0m\c"
  fi

  put_banner '  [A] もう一度遊ぶ　　ほかのキー: 終了  ' 40
}

# タイトル画面 (ウィンドウ全体に絵を描き、何かキーを押すとスタート)
put_opening(){
  cls
  if [ "$title_cache" ]; then
    printf '%s' "$title_cache"
  fi

  # 画面中央に、黒地の板 (幅48桁x高さ7行) を置いて3行の文字を出す
  op_w=48
  op_x=$(((win_cols - op_w) / 2 + 1))
  if ((amb == 2 && op_x % 2 == 0)); then
    ((op_x--))
  fi
  op_y=$(((win_rows - 7) / 2 + 1))
  op_sp=$(printf '%*s' $op_w '')
  for ((k = 0; k < 7; k++)) {
    cursor $((op_x - ox)) $((op_y + k))
    echo -e "\e[40m$op_sp\e[0m\c"
  }
  put_center $op_x $op_w $((op_y + 1)) "\e[40;${title_c}m" '東北プロコン'
  put_center $op_x $op_w $((op_y + 3)) "\e[40;97m" '1000年続く発酵文化に敬意を表して'
  put_center $op_x $op_w $((op_y + 5)) "\e[40;97m" '伝統的なシェルスクリプトで発酵クイズを実装'

  put_banner '  何かキーを押してください  ' 28
}

# 文字列の表示幅 (半角1・全角2) を disp_w に入れる
disp_width(){
  wrap_text "$1" 9999
  disp_w=$wrap_w
}

# 幅 w の板の中で、文字列を中央に書く  板の左端の桁 板の幅 行 色 文字列
put_center(){
  disp_width "$5"
  cursor $(($1 + ($2 - disp_w) / 2 - ox)) $3
  echo -e "$4$5\e[0m\c"
}

# 下から2行目 (bottom_margin の分だけ上) の中央に、黒地に白で文字を出す  文字列 表示幅
#   ▀ の区切りに合わせて奇数桁から書く
put_banner(){
  bn_x=$(((win_cols - $2) / 2 + 1))
  if ((amb == 2 && bn_x % 2 == 0)); then
    ((bn_x--))
  fi
  cursor $((bn_x - ox)) $((win_rows - 1 - bottom_margin))
  echo -e "\e[40;97m$1\e[0m\c"
  park
}

# 背景の絵

# 背景のドット絵ファイルを読み込む (1677万色中64色モード)
#   # で始まる行   : コメント
#   = 文字 RRGGBB  : パレット (1文字 = 1色。色は1677万色の中から絵ごとに選んである)
#   それ以外の行   : 1行 = 横1列 (1文字 = 1ドット)
load_background(){
  declare -gA pal_rgb
  pal_rgb=()
  bg_src=()
  while IFS= read -r line || [ -n "$line" ]
  do
    line=${line%$'\r'}
    case "$line" in
      ''|'#'*)
        continue
        ;;
      '= '*)
        read -r _ key hex <<< "$line"
        r=$((16#${hex:0:2})) g=$((16#${hex:2:2})) b=$((16#${hex:4:2}))
        pal_rgb[$key]="$r;$g;$b"
        ;;
      *)
        bg_src+=("$line")
        ;;
    esac
  done < "$1"
  bg_h=${#bg_src[@]}
  bg_w=${#bg_src[0]}
}

# 読み込んだ絵を文字「▀」で描く文字列にして bg_cache に作っておく
#   開始行 行数 [桁数] : 画面のこの範囲 (桁数を省略すると80桁) にぴったり収まるように描く
#   ▀ 1文字の上半分を文字色、下半分を背景色で塗るので、縦は 行数x2 ドットになる
#   横は ▀ が半角幅の端末なら 桁数 ドット、全角幅の端末 (RLogin の日本語設定など) なら 桁数÷2 ドット
#   色はフルカラー (38;2;R;G;B) で指定する
#   絵の大きさが違うときは、ドットを間引き・水増しして合わせる
make_cell(){
  bg_cache=
  mc_w=$((${3:-$bg_cols} / amb))
  mc_h=$(($2 * 2))
  mc_sp=$(printf '%*s' $amb '')
  for ((ty = 0; ty < $2; ty++)) {
    top=${bg_src[$((ty * 2 * bg_h / mc_h))]}
    bottom=${bg_src[$(((ty * 2 + 1) * bg_h / mc_h))]}
    bg_cache+=$'\e['"$(($1 + ty));1H"
    prev=
    for ((tx = 0; tx < mc_w; tx++)) {
      sx=$((tx * bg_w / mc_w))
      t=${pal_rgb[${top:sx:1}]}
      b=${pal_rgb[${bottom:sx:1}]}
      if [ "$t" = "$b" ]; then
        # 上下が同じ色なら背景色を付けた空白で済ませる (送る量が減る)
        sgr="48;2;$b"
        ch=$mc_sp
      else
        sgr="38;2;$t;48;2;$b"
        ch='▀'
      fi
      if [ "$sgr" != "$prev" ]; then
        bg_cache+=$'\e[0;'"${sgr}m"
        prev=$sgr
      fi
      bg_cache+=$ch
    }
    bg_cache+=$'\e[0m'
  }
}

put_background(){
  if [ "$bg_cache" ]; then
    cursor 1 $bg_top
    printf '%s' "$bg_cache"
  fi
}


# main

if [ ! -r "$quiz_file" ]; then
  echo "問題ファイル $quiz_file が見つかりません" >&2
  exit 1
fi

load_quiz
if ((quiz_total == 0)); then
  echo "問題ファイル $quiz_file に問題がありません" >&2
  exit 1
fi
if ((quiz_total < quiz_count)); then
  quiz_count=$quiz_total
fi

trap '' INT QUIT TSTP

init_tty
detect_width
# ウィンドウの大きさ (行 桁)。タイトル画面はウィンドウ全体に描く
win_size=$(stty size 2> /dev/null)
win_rows=${win_size% *} win_cols=${win_size#* }
if ! [[ $win_rows =~ ^[0-9]+$ && $win_cols =~ ^[0-9]+$ ]] || ((win_rows < 24 || win_cols < 80)); then
  win_rows=24 win_cols=80
fi

# 出題中の配置をウィンドウに合わせる (▀ の区切りに合わせて ox は偶数にする)
bg_rows=$win_rows
hud_sp=$(printf '%80s' '')
bg_cols=$win_cols
ox=$(((win_cols - 80) / 2))
ox=$((ox - ox % 2))
dy=$((win_rows - 24 - bottom_margin))

# 背景は最初に作っておき、あとは表示するだけにする
title_cache=
if [ -r "$title_bg_file" ]; then
  load_background "$title_bg_file"
  make_cell 1 $win_rows $win_cols
  title_cache=$bg_cache
fi
# 出題中の背景の候補を集める
#   名前が 2_haikei_2_mondi_ + 数字1桁 + .txt で、実際にあって読めるファイルだけを使う
#   (_10 や _a のような名前、存在しないファイルは対象にしない)
q_bg_n=0
for f in "$(dirname "$0")"/2_haikei_2_mondi_[0123456789].txt
do
  if [ -f "$f" ] && [ -r "$f" ]; then
    q_bg_file[$q_bg_n]=$f
    ((q_bg_n++))
  fi
done
q_bg_last=-1

# 出題中の背景をランダムに1枚選んで bg_cache に入れる
#   直前の問題と同じ絵は、ほかに候補があれば避ける
#   作った絵は q_bg_cache に覚えておき、2回目からは作り直さない
pick_q_background(){
  bg_cache=
  if ((q_bg_n == 0)); then
    return
  fi
  rand pick 0 $((q_bg_n - 1))
  if ((q_bg_n > 1 && pick == q_bg_last)); then
    pick=$(((pick + 1) % q_bg_n))
  fi
  q_bg_last=$pick
  if [ -z "${q_bg_cache[$pick]}" ]; then
    load_background "${q_bg_file[$pick]}"
    make_cell $bg_top $bg_rows $bg_cols
    q_bg_cache[$pick]=$bg_cache
  fi
  bg_cache=${q_bg_cache[$pick]}
}
put_opening
IFS= read -s -n 1 key

# 1回分のゲーム。結果画面で A を押すと、問題を選び直してもう一度
while :
do
  shuffle_quiz
  score=0
  result=()
  quit=

  for ((no = 1; no <= quiz_count; no++)) {
    id=${order[$no]}
    shuffle_choice $id
    pick_q_background
    put_question $no $id

    flush_key
    tick=$meter_max
    put_meter $tick

    while :
    do
      if ! IFS= read -s -n 1 -t $meter_step key; then
        key=timeout
      fi
      case "$key" in
        [123])
          break
          ;;
        q|Q)
          quit=1
          break
          ;;
        timeout)
          ((tick--))
          put_meter $tick
          if ((tick <= 0)); then
            key=0
            break
          fi
          ;;
      esac
    done
    if [ "$quit" ]; then
      break
    fi

    judge $key
    sleep 1
  }
  if [ "$quit" ]; then
    break
  fi

  put_result
  # 結果が出る前に押されていたキーで、うっかり終わらないようにする
  flush_key
  IFS= read -s -n 1 key
  case "$key" in
    a|A)
      ;;
    *)
      break
      ;;
  esac
done

quit_tty
exit
