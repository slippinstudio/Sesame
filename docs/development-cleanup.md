# 开发产物清理规则

只有用户明确要求时才执行清理。

## 允许清理范围（确认属于当前仓库）

- `build/`（Xcode DerivedData 与临时打包输出）
- `.build/`（SwiftPM 编译与测试缓存）

## 禁止清理范围

- 源码、`Git` 数据、Xcode 工程、配置文件与锁文件
- 任何用户运行数据（`~/Library/Application Support/Sesame/`、`~/Library/Logs/Sesame/`）
- 证书、密钥、1Password 或系统钥匙串内容
- 用途或归属不明的文件
