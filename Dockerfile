FROM debian:bookworm-slim

# ttyd : ブラウザの中に端末を出して、決めたコマンドだけを動かすソフト
#   Debian bookworm には ttyd のパッケージがないので、公式の配布ファイルを直接入れる
ADD https://github.com/tsl0922/ttyd/releases/download/1.7.7/ttyd.x86_64 /usr/local/bin/ttyd
RUN chmod +x /usr/local/bin/ttyd

# 日本語(UTF-8)とフルカラー表示
ENV LANG=C.UTF-8 TERM=xterm-256color COLORTERM=truecolor

WORKDIR /app
COPY 1_quiz_main.sh 2_haikei_*.txt 4_mondai_kotae.txt ./
RUN chmod +x 1_quiz_main.sh

# Render は待ち受けポートを PORT 環境変数で渡す (既定 10000)
#   -W : キー入力を受け付ける   -m 30 : 同時接続は30人まで
#   シェルではなくクイズだけを起動するので、見た人がコマンドを打つことはできない
CMD ["sh", "-c", "exec ttyd -W -m 30 -p ${PORT:-10000} -t fontSize=16 -t disableLeaveAlert=true bash /app/1_quiz_main.sh"]