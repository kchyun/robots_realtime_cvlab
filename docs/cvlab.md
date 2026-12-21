# CVLAB 로봇 서버 가이드

이 레포는 [uynitsuj/robots_realtime](https://github.com/uynitsuj/robots_realtime)
(`a8f5ff7`, 2026-09-09)에 **CVLAB 서버 전용 설정만** 더한 것입니다.
세션 기능(노드 구조, TUI, 녹화 형식)은 upstream 그대로입니다.

> [!CAUTION]
> **주의사항 (꼭 지킬 것)**
>
> 1. **쓰기 전에 연구실 Notion 의 "로봇 사용 현황" 표에 본인 시간을 등록합니다.**
>    다른 예약과 겹치지 않는지 먼저 확인합니다. 세션은 한 번에 하나만 실행할
>    수 있습니다.
> 2. **세션은 반드시 `q` 로 끕니다.** 터미널·tmux 를 닫거나, SSH 가 끊기거나,
>    `kill` 로 세션을 죽이면 팔이 영점으로 돌아가지 않고 **그 자리에서 바로 힘이
>    풀립니다** (팔이 떨어질 수 있음). 자세한 내용은 [3.7](#37-종료-방식별-동작).
> 3. **카메라 뷰를 절대 건드리지 않습니다.** 정책은 카메라 뷰에 생각보다
>    민감합니다. 모두가 같은 뷰를 쓰기 때문에 한 번 바뀌면 전체가 영향을 받습니다.
> 4. **로봇 영점을 함부로 바꾸지 않습니다.** action 은 초기화된 영점을 기준으로
>    측정됩니다. 영점이 바뀌면 그동안의 데이터와 정책이 무용지물이 됩니다
>    (i2rt 의 `set_zero.py` 실행 금지).
> 5. **문제가 생기면 먼저 power cycle 을 합니다.** 순서는 [4. 문제 해결](#4-문제-해결).

문서 구성:

| 장 | 내용 |
|---|---|
| [1. 서버 설정](#1-서버-설정) | 접속, CAN·카메라 연결, 포트 |
| [2. 로봇 시스템](#2-로봇-시스템) | 하드웨어, 소프트웨어 구조, 시작·종료 때 팔의 움직임 |
| [3. 사용법](#3-사용법) | 설치, Teleop·Inference 세션 실행, 종료 방식별 동작 |
| [4. 문제 해결](#4-문제-해결) | Power cycle, 증상별 해결 |
| [5. upstream 과 다른 점](#5-upstream-과-다른-점) | 추가·수정한 파일 |

## 1. 서버 설정

아래 값은 `_cvlab` config 에 이미 들어 있어서 따로 고칠 필요는 없습니다.

### 접속

계정은 공용 `cvlab-local`, SSH 포트는 22 입니다. 서버 IP 는 연구실 Notion 문서에
있습니다.

```bash
ssh cvlab-local@<서버 IP>

# 브라우저 뷰어(8080)를 내 PC 에서 보려면 포트를 같이 넘깁니다
ssh -L 8080:localhost:8080 cvlab-local@<서버 IP>
```

### CAN (팔 연결)

| 팔 | 인터페이스 | 설정 파일 |
|---|---|---|
| 팔로워 왼쪽 | `can_follower_l` | `robot_configs/yam/cvlab/left.yaml` |
| 팔로워 오른쪽 | `can_follower_r` | `robot_configs/yam/cvlab/right.yaml` |
| 리더 왼쪽 | `can_leader_l` | `robot_configs/yam/cvlab/leader_left.yaml` |
| 리더 오른쪽 | `can_leader_r` | `robot_configs/yam/cvlab/leader_right.yaml` |

CAN 이름은 udev(`/etc/udev/rules.d/90-can.rules`)가 붙이고, 어댑터를 꽂으면
자동으로 1 Mbit/s 로 올라옵니다. `ip -br link | grep can` 에서 4개 모두 `UP`
이면 정상입니다.

### 카메라

| 위치 | 모델 | 시리얼 | config 의 `name` |
|---|---|---|---|
| 상단 | RealSense D405 | `409122274072` | `camera_top` |
| 왼쪽 손목 | RealSense D405 | `409122271091` | `camera_left` |
| 오른쪽 손목 | RealSense D405 | `409122274500` | `camera_right` |

1280x720, 30 fps 로 씁니다.

### 포트

| 포트 | 용도 |
|---|---|
| 22 | SSH |
| 8080 | 브라우저 뷰어 (viser). 정책 / 카메라 확인 세션 |
| 8012 | 정책 서버 (OpenPI). 정책 세션 전에 먼저 실행 |

## 2. 로봇 시스템

### 하드웨어

| 장치 | 수량 | 역할 |
|---|---|---|
| YAM 팔로워 팔 | 2 (좌/우) | 실제로 작업하는 팔. 6축 + 그리퍼 |
| YAM 리더 팔 (teaching handle) | 2 (좌/우) | 사람이 잡고 움직이는 팔. 트리거로 그리퍼 조작 |
| RealSense D405 | 3 | 상단 1대 + 손목 좌/우 |
| USB-CAN 어댑터 | 4 | 팔 1대당 1개 |

### 소프트웨어 구조

YAML config 1개가 세션 1개입니다. 세션은 여러 노드로 이루어지고, 각 노드는 별도
프로세스로 돌면서 ZMQ 메시지 버스로 통신합니다. Teleop 과 inference 는 **명령을
만드는 AgentNode 만 다르고** 나머지는 같습니다.

| 노드 | 하는 일 |
|---|---|
| `AgentNode` | 명령(관절 위치) 생성. Teleop 에서는 리더 팔, inference 에서는 정책 |
| `RobotNode` | 명령을 받아 팔로워 팔 제어, 관절 상태 발행 |
| `CameraNode` | 카메라 이미지 발행 |
| `ViserMonitorNode` | 브라우저 뷰어 (보기 전용) |

```
리더 팔 ──CAN──▶ AgentNode (teleop) ─┐
                                     ├─▶ RobotNode ──CAN──▶ 팔로워 팔
정책 서버 ─WS──▶ AgentNode (정책)  ─┘
RealSense ─USB─▶ CameraNode ──▶ 녹화 / 정책 입력
```

자세한 구조는 [architecture.md](architecture.md) 를 봅니다.

### 시작과 종료 때 팔의 움직임

- **시작**: 팔로워가 2초 동안 영점(관절 0, 그리퍼 열림)으로 움직이고, 이후
  5초에 걸쳐 리더 자세로 따라붙습니다.
- **종료(`q`)**: 팔로워가 2초 동안 영점으로 돌아간 뒤 힘이 풀립니다. 리더 팔은
  그 자리에서 힘이 풀립니다.
- **명령이 끊기면**: 모터는 명령이 0.4초 끊기면 damping 모드로 들어가 힘이
  풀립니다. 세션을 `q` 가 아닌 방법으로 끄면 이 상태가 됩니다.

## 3. 사용법

### 3.1 설치 (최초 1회)

```bash
git clone --recurse-submodules https://github.com/kchyun/robots_realtime_cvlab.git
cd robots_realtime_cvlab
uv sync
```

### 3.2 시작 전 확인

**다른 사람이 로봇을 쓰고 있지 않은지 확인하세요.** 팔로워 CAN 에 패킷이
흐르고 있으면 누군가 사용 중입니다.

```bash
pgrep -af 'rr-session|lerobot'          # 실행 중인 로봇 세션
ip -s link show can_follower_l | sed -n '3,4p'   # 두 번 실행해 RX 값이 늘면 사용 중
```

모든 명령은 레포 폴더에서 실행합니다. SSH 가 끊겨도 세션이 죽지 않도록 tmux
안에서 실행하고, 끝낼 때는 tmux 를 닫지 말고 TUI 에서 `q` 를 누릅니다.

```bash
cd <레포 경로>/robots_realtime_cvlab
tmux new -s <이름>_robot                # 다시 붙기: tmux attach -t <이름>_robot
```

### 3.3 카메라 확인 (팔은 움직이지 않음)

```bash
uv run rr-session configs/yam/yam_cameras_cvlab.yaml
```

`http://localhost:8080` 에서 세 카메라 화면을 봅니다.

### 3.4 Teleop (리더 팔 → 팔로워 팔)

```bash
uv run rr-session configs/yam/yam_bimanual_yam_leader_cvlab.yaml \
    --save-root /mnt/hdd1/<이름>/rr_recordings
```

- **시작 전 리더 팔을 시작 자세 근처에 두세요.**
- 리더 팔은 종료할 때 그 자리에서 힘이 풀리므로, `q` 를 누르기 전에
  내려놓거나 손으로 잡습니다.
- Teleop config 에는 뷰어가 없습니다. 화면은 3.3 의 카메라 확인 세션으로 미리
  봅니다.

### 3.5 Inference (OpenPI 정책)

세션보다 **정책 서버를 먼저** 띄워야 합니다. 창 두 개(tmux 창 두 개)를 씁니다.

**창 1: 정책 서버** (`127.0.0.1:8012`). 이 레포에는 서버가 들어 있지 않습니다.
config 는 [openpi](https://github.com/Physical-Intelligence/openpi) 서버를
기준으로 하며, openpi 폴더에서 다음과 같이 띄웁니다.

```bash
cd <openpi 경로>
uv run scripts/serve_policy.py --port 8012 \
    policy:checkpoint --policy.config=<학습 config 이름> --policy.dir=<체크포인트 폴더>
```

서버 로그에 포트를 열었다는 줄이 나올 때까지 기다립니다. 확인:
`ss -ltn | grep 8012`

**창 2: 세션**

```bash
uv run rr-session configs/yam/yam_bimanual_openpi_policy_cvlab.yaml \
    --save-root /mnt/hdd1/<이름>/rr_recordings/<정책 이름>
```

- **일시정지 상태로 시작합니다.** `space` 를 누르면 정책이 팔을 제어하기
  시작하고 녹화도 같이 시작됩니다.
- `space` 를 다시 누르면 명령만 멈춥니다(녹화는 계속). `r` 로 저장,
  `d` 로 버립니다. 240초가 지나면 자동으로 저장되고 일시정지됩니다.
- `--save-root` 를 빼면 config 의 `recordings/{policy_name}` 을 씁니다. 서버가
  정책 이름을 알려주지 않으면 폴더 이름이 글자 그대로 `{policy_name}` 이
  되므로, `--save-root` 를 주는 편이 좋습니다.
- 서버가 다른 컴퓨터에 있으면 config 의 `agent_kwargs.ip`, `port` 를 바꿉니다.
- 카메라 입력은 224x224 center crop 입니다. 체크포인트의 학습 설정과 다르면
  config 의 `publish_resize`, `image_topics` 를 맞추세요.
- 이 서버에는 아직 openpi 가 설치되어 있지 않습니다 (2026-12-21 기준). 지금
  이 장비에서 쓰는 LeRobot 정책 서버(`lerobot_bridge`)는 개인 fork 전용이라
  이 레포에는 넣지 않았습니다.

### 3.6 TUI 키와 녹화 결과

| 키 | 동작 |
|---|---|
| `r` | 녹화 시작 / 정지(저장) |
| `d` | 녹화 중인 에피소드 버리기 |
| `space` | 로봇 명령 일시정지 / 재개 |
| `q` | 종료 |

```
<save_root>/<YYYYMMDD>/episode_<HHMMSS>_<id>/
├── yam_leader_left.mcap, yam_leader_right.mcap   # 명령 (teleop, 200 Hz)
├── openpi_policy.mcap                            # 명령 (정책, 30 Hz)
├── yam_left.mcap, yam_right.mcap                 # 팔로워 상태 (200 Hz)
├── camera_{top,left,right}-images-rgb.mp4        # 1280x720 영상
├── camera_{top,left,right}-rgb-timestamp.npy     # 프레임별 시각
└── session_meta.json
```

재생: `uv run rr-replay <에피소드 폴더>` → `http://localhost:8080`.
정책 에피소드와 sim 에피소드만 열립니다. 리더 teleop 에피소드는 upstream
`rr-replay` 가 지원하지 않으므로 MP4 / MCAP 을 직접 확인하세요.

### 3.7 종료 방식별 동작

| 종료 방식 | 팔 동작 |
|---|---|
| `q` (정상) | 팔로워가 2초 동안 영점으로 돌아간 뒤 힘이 풀림. 리더는 그 자리에서 힘이 풀림 |
| `Ctrl-C` | 팔로워는 영점으로 돌아감. 그래도 `q` 를 쓸 것 |
| 터미널·tmux 닫기, SSH 끊김 | 영점 복귀 없이 **바로 힘이 풀림** |
| `kill <PID>` | 약 3초 동안 계속 움직인 뒤, 영점 복귀 없이 **힘이 풀림** |
| `kill -9 <PID>` | TUI 만 죽고 **로봇은 계속 움직임**. `pgrep -af rr-session` 으로 남은 프로세스를 찾아 종료해야 하고, 그때 힘이 풀림 |

- `shutdown_duration_s`(2초)를 늘리지 마세요. `q` 후 3초가 지나면 노드가 강제
  종료되므로, 2.5초 이상이면 영점에 닿기 전에 힘이 풀립니다.
- 위 표는 하드웨어 없이(가짜 드라이버) 확인한 결과입니다 (2026-12-16).
  힘이 풀리는 것은 모터의 기본 timeout(명령이 0.4초 끊기면 damping 모드) 동작입니다.

## 4. 문제 해결

> [!TIP]
> **문제가 생기면 먼저 power cycle**
>
> 센서 오류가 나거나 세션에서 팔이 떨어져 나가면, 먼저 아래 순서로 다시
> 시도합니다. 많은 문제가 이것으로 해결됩니다.
>
> 1. 세션을 `q` 로 종료합니다.
> 2. 모든 팔(리더, 팔로워)의 전원을 끕니다. 힘이 풀리니 팔을 손으로 받칩니다.
> 3. 5초 뒤 전원을 다시 켭니다.
> 4. 세션을 다시 실행합니다.

| 증상 | 확인할 것 |
|---|---|
| SSH 접속이 안 됨 | 포트가 22 인지 확인 (`ssh -p 22 ...`). 다른 포트는 방화벽에서 막힘. 내부망 연결도 확인 |
| CAN 인터페이스가 DOWN | `bash scripts/setup_can_yam_bimanual_cvlab.sh` (sudo 필요, 세션이 돌고 있을 때는 금지) |
| 카메라 노드가 시작하지 못함 | 다른 프로세스가 카메라를 잡고 있는지 확인. 연결된 시리얼은 아래 명령으로 확인 |
| 녹화 정지 / 종료 키가 먹지 않음 | Teleop config 의 RobotNode 에 `poll_freq: 200` 줄이 있는지 확인 (지우면 안 됨) |
| 시작 직후 그리퍼가 멈추거나 뜨거워짐 | 모터 7의 영점이 틀어진 것. `robot_configs/yam/cvlab/*.yaml` 주석대로 `gripper_limits` 를 다시 측정 (영점 자체는 바꾸지 않음) |
| 리더 손잡이가 위로 밀려 올라감 / 처짐 | 리더 config 의 `gravity_comp_factor` 를 조정 |
| 정책 세션 저장 폴더가 `{policy_name}` 그대로임 | 정책 서버보다 세션을 먼저 켰거나, 서버가 정책 이름을 알려주지 않는 것. 서버를 먼저 켜고, 그래도 같으면 `--save-root` 로 폴더를 직접 지정 |
| 노드 로그 | TUI 아래에 표시되는 `logs: /tmp/rr_logs_*` 폴더 |

연결된 RealSense 목록:

```bash
uv run python -c "import pyrealsense2 as rs; [print(d.get_info(rs.camera_info.name), d.get_info(rs.camera_info.serial_number)) for d in rs.context().query_devices()]"
```

팔 전원을 끄면 힘이 풀려 팔이 떨어집니다. 전원을 끌 때는 반드시 팔을 손으로
받칩니다.

## 5. upstream 과 다른 점

추가한 파일:

| 파일 | 내용 |
|---|---|
| `robot_configs/yam/cvlab/{left,right}.yaml` | 팔로워: CAN 이름, 3번 관절 한계 `[0, 3.14]`, 측정한 그리퍼 한계 |
| `robot_configs/yam/cvlab/leader_{left,right}.yaml` | 리더: CAN 이름, 오른쪽 `gravity_comp_factor: 1.10` |
| `configs/yam/yam_bimanual_yam_leader_cvlab.yaml` | Teleop 세션 |
| `configs/yam/yam_bimanual_openpi_policy_cvlab.yaml` | 정책 세션 |
| `configs/yam/yam_cameras_cvlab.yaml` | 카메라 확인 세션 |
| `scripts/setup_can_yam_bimanual_cvlab.sh` | CAN 복구용 (평소에는 불필요) |
| `docs/cvlab.md` | 이 문서 |

수정한 upstream 파일:

| 파일 | 수정 | 이유 |
|---|---|---|
| `dependencies/i2rt` (submodule) | `7b6d501` → `78b1ba1` (v1.1.2) | 이 서버의 팔이 계속 써 온 i2rt 버전 |
| `pyproject.toml`, `uv.lock` | `pyrealsense2` 를 필수 의존성으로 | `uv sync` 만으로 카메라 드라이버가 설치되도록 |
| `robots_realtime/sensors/cameras/realsense_camera.py` | 시작 후 1초 대기, 프레임 대기 1초 → 5초 | 첫 프레임 타임아웃으로 카메라 노드가 죽는 것 방지 |
| `README.md` | 이 문서 링크 | |

Teleop config 가 upstream `yam_bimanual_yam_leader.yaml` 과 다른 값:

- 팔로워 `poll_freq: 200` (upstream 의 `*_xdof_hq_us05.yaml` 과 동일).
  **지우지 마세요.** 없으면 팔로워 노드가 쉬지 않고 도는 모드로 들어가
  노드가 멈추고, 녹화 정지 / 종료 키가 먹지 않습니다.
- 시작 / 종료 자세의 그리퍼 `0.98` (열림), `ramp_duration_s: 5.0`
- `bilateral_kp: 0.0` (햅틱 피드백 끔)
- RealSense 카메라 3대 추가
