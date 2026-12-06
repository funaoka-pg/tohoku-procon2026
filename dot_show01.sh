#!/bin/bash
#
# dot_show01.sh - テキストで書いたドット絵を端末に表示する
#
#   ./dot_show01.sh [-b] [-z 倍率] [ドット絵ファイル]
#
#   既定      : Sixel で本物の画素として表示 (倍率 3)
#   -b        : 文字 ▀ で表示 (Sixel 非対応の端末用。1文字に縦2ドット)
#   -z 倍率   : Sixel 表示の拡大倍率 (1～8)
#
# ドット絵ファイルの形式 (img2dot.py で画像から作れる)
#   # で始まる行   : コメント
#   = 文字 RRGGBB  : パレット (1文字 = 1色)
#   それ以外の行   : 1行 = 横1列 (1文字 = 1ドット)

mode=sixel
zoom=3
while getopts bz: opt
do
  case $opt in
    b) mode=block ;;
    z) zoom=$OPTARG ;;
    *) exit 1 ;;
  esac
done
shift $((OPTIND - 1))
dot_file=${1:-$(dirname "$0")/dot01.txt}

if [ ! -r "$dot_file" ]; then
  echo "ドット絵ファイル $dot_file が見つかりません" >&2
  exit 1
fi
if ! [[ $zoom =~ ^[1-8]$ ]]; then
  echo "倍率は 1～8 で指定してください" >&2
  exit 1
fi


# ファイルを読み込む

declare -A pal_rgb     # 文字 -> "R;G;B"   (文字表示用)
declare -A pal_pct     # 文字 -> "R;G;B"   (Sixel 用 0～100%)
declare -A pal_no      # 文字 -> Sixel の色番号
rows=()
pal_n=0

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
      pal_pct[$key]="$((r * 100 / 255));$((g * 100 / 255));$((b * 100 / 255))"
      pal_no[$key]=$pal_n
      ((pal_n++))
      ;;
    *)
      rows+=("$line")
      ;;
  esac
done < "$dot_file"

height=${#rows[@]}
width=${#rows[0]}


# Sixel で表示

show_sixel()
{
  # Sixel の1文字は縦6ドット分。値 0～63 を文字 ? ～ ~ に対応させる
  for ((v = 0; v < 64; v++)) {
    printf -v sixch[$v] "\\$(printf '%03o' $((63 + v)))"
  }

  out=$'\eP0;1;0q'"\"1;1;$((width * zoom));$((height * zoom))"
  for key in "${!pal_no[@]}"
  do
    out+="#${pal_no[$key]};2;${pal_pct[$key]}"
  done

  seen=()
  for ((band = 0; band < height * zoom; band += 6)) {
    bits=()
    used=()
    # この帯(縦6ドット)に出てくる色ごとに、列ごとのビットを集める
    for ((j = 0; j < 6 && band + j < height * zoom; j++)) {
      row=${rows[$(((band + j) / zoom))]}
      for ((x = 0; x < width; x++)) {
        n=${pal_no[${row:x:1}]}
        if [ "${seen[$n]}" != "$band" ]; then
          seen[$n]=$band
          used+=($n)
        fi
        ((bits[n * width + x] |= 1 << j))
      }
    }
    # 色ごとに1列分の Sixel 文字を出す (同じ文字の連続は !回数 でまとめる)
    for n in "${used[@]}"
    do
      out+="#$n"
      prev=-1 run=0
      for ((x = 0; x <= width; x++)) {
        if ((x < width)); then
          v=$((bits[n * width + x]))
        else
          v=-2
        fi
        if ((v == prev)); then
          ((run += zoom))
          continue
        fi
        if ((prev >= 0)); then
          if ((run > 3)); then
            out+="!$run${sixch[$prev]}"
          else
            for ((k = 0; k < run; k++)) {
              out+=${sixch[$prev]}
            }
          fi
        fi
        prev=$v run=$zoom
      }
      out+='$'
    done
    out+='-'
  }
  out+=$'\e\\'
  printf '%s\n' "$out"
}


# 文字 ▀ で表示 (上のドットを文字色、下のドットを背景色にする)

show_block()
{
  out=
  for ((y = 0; y < height; y += 2)) {
    top=${rows[$y]}
    bottom=${rows[$((y + 1))]}
    prev=
    for ((x = 0; x < width; x++)) {
      t=${top:x:1}
      b=${bottom:x:1}
      if [ -n "$b" ]; then
        sgr="38;2;${pal_rgb[$t]};48;2;${pal_rgb[$b]}"
      else
        sgr="0;38;2;${pal_rgb[$t]}"
      fi
      if [ "$sgr" != "$prev" ]; then
        out+=$'\e['"${sgr}m"
        prev=$sgr
      fi
      out+='▀'
    }
    out+=$'\e[0m\n'
  }
  printf '%s' "$out"
}


if [ $mode = sixel ]; then
  show_sixel
else
  show_block
fi
