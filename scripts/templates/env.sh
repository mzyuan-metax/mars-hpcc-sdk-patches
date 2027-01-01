# env.sh —— 环境变量唯一入口（手动 source 用；系统级注入走 /etc/profile.d/hpcc-patches.sh）
# 幂等：重复 source 不叠加重复 PATH 段。
# set -u 稳健：未设变量以 ${VAR:-} 形式引用（探针/脚本环境 source 不炸）。
HPCC_PATCHES_HOME="${HPCC_PATCHES_HOME:-/opt/hpcc-patches}"
export HPCC_PATCHES_HOME

case ":${CPLUS_INCLUDE_PATH:-}:" in
  *":$HPCC_PATCHES_HOME/include:"*) ;;
  *) export CPLUS_INCLUDE_PATH="$HPCC_PATCHES_HOME/include${CPLUS_INCLUDE_PATH:+:$CPLUS_INCLUDE_PATH}" ;;
esac
case ":${CPATH:-}:" in
  *":$HPCC_PATCHES_HOME/include:"*) ;;
  *) export CPATH="$HPCC_PATCHES_HOME/include${CPATH:+:$CPATH}" ;;
esac
case ":${LD_LIBRARY_PATH:-}:" in
  *":$HPCC_PATCHES_HOME/lib:"*) ;;
  *) export LD_LIBRARY_PATH="$HPCC_PATCHES_HOME/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
esac
case ":${PYTHONPATH:-}:" in
  *":$HPCC_PATCHES_HOME/standin:"*) ;;
  *) export PYTHONPATH="$HPCC_PATCHES_HOME/standin${PYTHONPATH:+:$PYTHONPATH}" ;;
esac