# Feishu Bridge Skill

让别的 agent 也能像这样在飞书里跟用户聊天：一键安装，扫码授权，即可使用。

## 一键安装

```bash
git clone https://github.com/<owner>/feishu-bridge-keepalive.git
cd feishu-bridge-keepalive && bash install.sh
```

安装脚本会：复制桥代码 → 建 venv 装依赖 → 出一张二维码让你扫码建应用
（App ID 和 App Secret 自动写好，不用手填）→ 拿去飞书验一次 → 装好
systemd 服务并启动。

## 扫码建应用（安装流程里的一步，不用手填 ID）

建应用不用去控制台手动填表。`install.sh` 会跑 `bridge/bin/register_app.py`，
用官方扫码建应用流程（`lark.register_app`）出一张二维码：

1. 脚本打印出二维码图片的路径，把图片只发给用户一个人看；
2. 用户用手机飞书扫码，在确认页上检查应用名、权限和事件订阅，点确认；
3. 应用建好，App ID 和 App Secret 自动写进 `config.json` 和
   `credentials.json`（0600），扫码用户的 open_id 写进白名单；
4. 二维码一次有效，过期重跑脚本就行。

扫码建完还要去控制台核对三件事，缺了就补上，然后创建新版本并发布：
机器人能力已开、`im.message.receive_v1` 订阅且接收方式是**长连接**、
`im:message` 和 `im:message:send_as_bot` 权限已开。接收方式扫码流程设不了，
只能在控制台里改，这一步不能省。

扫码成功页有个“打开应用”按钮，点一下直接进机器人私聊，在里面发句话，
1 分钟内应该收到回复。如果企业不允许扫码建应用，安装脚本会退回手动输入
App ID 和 App Secret。

## 三层保活（全是脚本，零 Token）

桥装好只是第一步，沙箱休眠和虚拟机重建才是日常。本仓库在原桥之上
多带一层保活（`install.sh` 最后一步自动装，或单独跑
`bash install-keepalive.sh`）：

1. **每分钟 cron 看门狗**（`bridge/bin/watchdog.sh`）：查服务存活，
   还会看最近 5 分钟日志判断长连接是不是"假死"（报错一片、成功为零），
   异常直接调 `ensure-running.sh` 就地恢复；日志超 10MB 自动裁剪。
2. **60 秒健康探针**（`hooks/feishu-bridge-health.sh`）：发现桥挂了，
   先在脚本里自己修，修好不吭声；只有脚本也修不好才唤醒 agent
   （5 分钟冷却），避免 agent 被反复空唤醒烧 Token。
3. **开机钩子**（`hooks/home-init.sh` + `~/init.sh`）：沙箱每次启动或
   重建后约 1 分钟内自动把桥和看门狗一起拉起来，全程不需要 agent。

三层都是纯脚本：一切正常时不唤醒 agent、不花 Token。

## 坑（都是实打实踩过的，装之前先看）

- **沙箱一重置，`/etc` 下的 unit 文件就没了，桥就断了。** 参考安装上
  因此累计自动恢复 185 次（截至 2026-11-26）。解决办法就是上面的
  三层保活——别指望桥"从不断"，要让它"断了能自己接回来"。
- **飞书不重发 WebSocket 事件。** 桥断线期间收到的消息会丢，靠桥里
  60 秒轮询线程补回来；但只补 24 小时内、有历史记录的会话，超过
  2 小时的消息直接过期不回。
- **机器人显示的名字不是应用名。** 机器人显示的名字常常不是应用名，用户很容易发错会话然后以为桥坏了——先确认发的是哪个会话。
- **App Secret 不能走保险库。** 飞书一次要两个 secret，保险库一次只存
  一个，所以 secret 只能存 `credentials.json`（0600），且必须用户明确同意。
- **代理配置每次重启都会变。** 沙箱环境的出口代理凭证会轮换，
  `ensure-running.sh` 每次运行都从当前环境重新生成 `proxy.env`，
  千万别手改、别打印；普通服务器没代理也能直接跑。
- **只支持文字消息**，图片文件都不行；群聊要 @ 机器人且配好 `bot_open_id`。
- **依赖要锁版本**：`lark-oapi==1.6.1`、`websockets==17.4`，别浮动。

完整说明（给 agent 看的 skill 全文）见 [SKILL.md](SKILL.md)，
内部结构见 [bridge/BRIDGE.md](bridge/BRIDGE.md)，踩坑全记录见
[references/pitfalls.md](references/pitfalls.md)。

## 来源

单机桥本体基于 okvm/feishu-bridge-skill 的设计与代码整理，
三层保活为针对沙箱休眠/重建失联问题的增强补丁，现已并入本仓库
成为一体：原桥负责"通"，保活负责"不断线"。
