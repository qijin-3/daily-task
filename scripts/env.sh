# 选一个能用的 Swift 工具链。
# Xcode 装好但还没同意许可时，系统默认的 swift 会直接退出；
# 这时退回 Command Line Tools，构建照常能跑。
if [ -z "${DEVELOPER_DIR:-}" ]; then
  if ! swift --version >/dev/null 2>&1 && [ -d /Library/Developer/CommandLineTools ]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
  fi
fi
