#!/usr/bin/env bash
# 向 alerts.v1 注入告警，供 221b-go 的 Kafka ingest 消费。
#
# 报文是 api/b221/v1/investigation.proto 里 Alert 的 protojson。
# internal/server/ingest.go 用 protojson.Unmarshal 解码，解不开的记录进 DLQ。
# 记录键是 tenant_id:case_key，同一案件落到同一分区。
#
# 默认值对齐 221b-go/configs/config.yaml：
#   brokers     127.0.0.1:19092
#   alert_topic alerts.v1
#   dlq_topic   alerts.dlq.v1
#   group       b221-ingest（消费者使用，本脚本不加入组）
#
# 根目录 docker-compose 把 Redpanda 发布在 9092。Go 连的地址和这里必须是同一个 broker。
#   KAFKA_BROKER=127.0.0.1:9092 ./scripts/produce-alerts.sh
#
# 场景来自 221b-go/testdata/scenario_mule.json，并对应数据库方案里的张伟链路：
#   AL-0  case_system      并案键 TH004   上游入金
#   AL-1  payment_message  并案键 HK001   张伟 HK001 -> HK002  50,000.00 HKD
#   AL-2  core             并案键 HK001   陈美玲 / 吉星贸易，分层转出到 TH004
#   AL-3  screening        并案键 HK001   英文名 ZHANG WEI，无交易
# amount_minor 以分为单位：50,000.00 HKD = 5000000。
# source 只能是 core、screening、kyc、case_system、payment_message。

set -euo pipefail

BROKER="${KAFKA_BROKER:-127.0.0.1:19092}"
TOPIC="${KAFKA_ALERT_TOPIC:-alerts.v1}"
DLQ_TOPIC="${KAFKA_DLQ_TOPIC:-alerts.dlq.v1}"
CONTAINER="${REDPANDA_CONTAINER:-}"
FRESH=0
PRINT_ONLY=0
SKIP_CREATE=0

usage() {
  cat <<'EOF'
用法: ./scripts/produce-alerts.sh [选项]

把四条 mule 告警写入 alerts.v1，供 Go ingest（消费组 b221-ingest）消费。

选项:
  --broker ADDR      Kafka 地址，默认 127.0.0.1:19092，也可用 KAFKA_BROKER
  --topic NAME       告警主题，默认 alerts.v1
  --dlq-topic NAME   死信主题，默认 alerts.dlq.v1。脚本只创建它，不写入
  --fresh            给 alert_id 和 txn_id 加时间后缀，避开 Go 的幂等键
  --print            只把「键<TAB>报文」打到标准输出，不连接 Kafka
  --skip-create      不创建主题
  -h, --help

同一 alert_id 再投一次会被 Go 当成已处理。要再开一轮，加 --fresh。
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --broker) BROKER="$2"; shift 2 ;;
    --topic) TOPIC="$2"; shift 2 ;;
    --dlq-topic) DLQ_TOPIC="$2"; shift 2 ;;
    --fresh) FRESH=1; shift ;;
    --print) PRINT_ONLY=1; shift ;;
    --skip-create) SKIP_CREATE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1" >&2; usage >&2; exit 2 ;;
  esac
done

if ! command -v python3 >/dev/null 2>&1; then
  echo "需要 python3 来生成 JSON" >&2
  exit 1
fi

SUFFIX=""
if [[ "$FRESH" -eq 1 ]]; then
  SUFFIX="-$(date +%s)"
fi

records() {
  ALERT_SUFFIX="$SUFFIX" python3 - <<'PY'
import json, os, sys

suffix = os.environ.get("ALERT_SUFFIX", "")

def ident(value):
    return value + suffix if suffix else value

def emit(alert):
    body = json.loads(json.dumps(alert))
    body["alertId"] = ident(body["alertId"])
    for txn in body.get("txns", []):
        txn["txnId"] = ident(txn["txnId"])
    key = body["tenantId"] + ":" + body["caseKey"]
    sys.stdout.write(key + "\t" + json.dumps(body, ensure_ascii=False, separators=(",", ":")) + "\n")

# 50,000.00 HKD = 5000000 minor. protojson 把 int64 编成字符串。
emit({
    "alertId": "AL-0",
    "tenantId": "bank-hk-01",
    "source": "case_system",
    "caseKey": "TH004",
    "occurredAt": "2026-03-01T04:00:00Z",
    "subjects": [{
        "names": [{"text": "SOMCHAI K.", "lang": "en"}],
        "idNoHash": "h-th-77",
        "accounts": ["TH004"],
    }],
    "txns": [{
        "txnId": "t9",
        "fromAccount": "TH999",
        "toAccount": "TH004",
        "amountMinor": "1200000",
        "currency": "HKD",
        "bookedAt": "2026-03-01T03:00:00Z",
    }],
})

emit({
    "alertId": "AL-1",
    "tenantId": "bank-hk-01",
    "source": "payment_message",
    "caseKey": "HK001",
    "occurredAt": "2026-03-15T02:05:00Z",
    "subjects": [{
        "names": [
            {"text": "张伟", "lang": "zh"},
            {"text": "ZHANG Wei", "lang": "en"},
        ],
        "idNoHash": "h-hk-01",
        "accounts": ["HK001"],
    }],
    "txns": [{
        "txnId": "t1",
        "fromAccount": "HK001",
        "toAccount": "HK002",
        "amountMinor": "5000000",
        "currency": "HKD",
        "bookedAt": "2026-03-15T02:00:00Z",
    }],
    "documents": [{"docId": "doc-88", "languages": ["zh", "en"]}],
})

emit({
    "alertId": "AL-2",
    "tenantId": "bank-hk-01",
    "source": "core",
    "caseKey": "HK001",
    "occurredAt": "2026-03-15T02:45:00Z",
    "subjects": [
        {
            "names": [
                {"text": "陈美玲", "lang": "zh"},
                {"text": "CHAN Mei Ling", "lang": "en"},
            ],
            "idNoHash": "h-hk-02",
            "accounts": ["HK002"],
        },
        {
            "names": [
                {"text": "Lucky Star Trading Ltd", "lang": "en"},
                {"text": "吉星贸易有限公司", "lang": "zh"},
            ],
            "idNoHash": "br-5566",
            "accounts": ["HK003"],
        },
    ],
    "txns": [
        {"txnId": "t1", "fromAccount": "HK001", "toAccount": "HK002", "amountMinor": "5000000", "currency": "HKD", "bookedAt": "2026-03-15T02:00:00Z"},
        {"txnId": "t2", "fromAccount": "HK002", "toAccount": "HK003", "amountMinor": "2400000", "currency": "HKD", "bookedAt": "2026-03-15T02:12:00Z"},
        {"txnId": "t3", "fromAccount": "HK002", "toAccount": "HK003", "amountMinor": "2500000", "currency": "HKD", "bookedAt": "2026-03-15T02:15:00Z"},
        {"txnId": "t4", "fromAccount": "HK003", "toAccount": "TH004", "amountMinor": "4850000", "currency": "HKD", "bookedAt": "2026-03-15T02:40:00Z"},
        {"txnId": "t5", "fromAccount": "HK003", "toAccount": "HK005", "amountMinor": "3000000", "currency": "HKD", "bookedAt": "2026-03-15T01:50:00Z"},
    ],
})

emit({
    "alertId": "AL-3",
    "tenantId": "bank-hk-01",
    "source": "screening",
    "caseKey": "HK001",
    "occurredAt": "2026-03-15T03:00:00Z",
    "subjects": [{
        "names": [{"text": "ZHANG WEI", "lang": "en"}],
    }],
})
PY
}

if [[ "$PRINT_ONLY" -eq 1 ]]; then
  records
  exit 0
fi

MODE=""
if command -v rpk >/dev/null 2>&1; then
  MODE="rpk"
elif command -v kcat >/dev/null 2>&1; then
  MODE="kcat"
else
  if [[ -z "$CONTAINER" ]] && command -v docker >/dev/null 2>&1; then
    CONTAINER="$(docker ps --format '{{.Names}}' | grep -E '^(221b-redpanda|b221-redpanda)$' | head -n 1 || true)"
  fi
  if [[ -n "$CONTAINER" ]]; then
    MODE="docker"
  fi
fi

if [[ -z "$MODE" ]]; then
  echo "没有可用的 Kafka 客户端。安装 rpk 或 kcat，或先启动 Redpanda 容器（221b-redpanda / b221-redpanda）。" >&2
  exit 1
fi

if [[ "$MODE" == "docker" && "$BROKER" != *":9092" ]]; then
  echo "本机没有 rpk/kcat，改为在容器 ${CONTAINER} 内写入。" >&2
  echo "容器内的监听和 Go 的 ${BROKER} 不一定是同一个端口。根目录 compose 对外是 9092。" >&2
fi

rpk_shell() {
  if [[ "$MODE" == "docker" ]]; then
    docker exec "$CONTAINER" rpk "$@"
  else
    rpk --brokers "$BROKER" "$@"
  fi
}

create_topic() {
  local name="$1"
  local parts="$2"
  local out rc
  set +e
  out="$(rpk_shell topic create "$name" --partitions "$parts" --replicas 1 2>&1)"
  rc=$?
  set -e
  if [[ "$rc" -eq 0 ]]; then
    echo "已创建主题 ${name}（分区 ${parts}）"
    return
  fi
  if printf '%s' "$out" | grep -qiE 'already exists|TOPIC_ALREADY_EXISTS'; then
    echo "主题 ${name} 已存在"
    return
  fi
  printf '%s\n' "$out" >&2
  exit 1
}

if [[ "$SKIP_CREATE" -eq 0 && "$MODE" != "kcat" ]]; then
  create_topic "$TOPIC" 3
  create_topic "$DLQ_TOPIC" 1
elif [[ "$SKIP_CREATE" -eq 0 ]]; then
  echo "当前客户端是 kcat，不会创建主题。Redpanda 默认会在首次写入时自动建主题。" >&2
fi

count=0
while IFS=$'\t' read -r key value; do
  [[ -z "${key:-}" ]] && continue
  case "$MODE" in
    rpk)
      printf '%s\n' "$value" | rpk topic produce "$TOPIC" --brokers "$BROKER" --key "$key" >/dev/null
      ;;
    kcat)
      printf '%s\n' "$value" | kcat -P -b "$BROKER" -t "$TOPIC" -k "$key"
      ;;
    docker)
      printf '%s\n' "$value" | docker exec -i "$CONTAINER" rpk topic produce "$TOPIC" --key "$key" >/dev/null
      ;;
  esac
  echo "已写入 ${TOPIC}  key=${key}  alert=$(printf '%s' "$value" | python3 -c 'import json,sys; print(json.load(sys.stdin)["alertId"])')"
  count=$((count + 1))
done < <(records)

echo "共写入 ${count} 条。Go 消费组 b221-ingest 会从 ${BROKER} 的 ${TOPIC} 读取。"
echo "同一 alert_id 再次投递会被幂等跳过。新的一批: ./scripts/produce-alerts.sh --fresh"
