#!/bin/sh
case "$1" in
    stop|kill) exec /koolshare/scripts/easytier_config.sh stop ;;
    *) exec /koolshare/scripts/easytier_config.sh boot ;;
esac
