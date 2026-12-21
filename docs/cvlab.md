# CVLAB 로봇 서버 가이드

이 레포는 [uynitsuj/robots_realtime](https://github.com/uynitsuj/robots_realtime)
(`a8f5ff7`, 2026-09-09)에 **CVLAB 서버 전용 설정만** 더한 것입니다.
세션 기능(노드 구조, TUI, 녹화 형식)은 upstream 그대로입니다.

## 1. 장비 연결 (I/O)

| 장치 | 이름 / 주소 | 비고 |
|---|---|---|
| 왼쪽 팔로워 팔 | CAN `can_follower_l` | 1 Mbit/s |
| 오른쪽 팔로워 팔 | CAN `can_follower_r` | 1 Mbit/s |
| 왼쪽 리더 팔 | CAN `can_leader_l` | teaching handle |
| 오른쪽 리더 팔 | CAN `can_leader_r` | teaching handle |
| 상단 카메라 `camera_top` | RealSense D405 `409122274072` | 1280x720, 30 fps |
| 왼쪽 손목 카메라 `camera_left` | RealSense D405 `409122271091` | 1280x720, 30 fps |
| 오른쪽 손목 카메라 `camera_right` | RealSense D405 `409122274500` | 1280x720, 30 fps |
| 뷰어 (viser) | 포트 `8080` | 정책 / 카메라 확인 세션 |
| 정책 서버 (OpenPI) | `127.0.0.1:8012` | 정책 세션 전에 먼저 실행 |

CAN 이름은 udev(`/etc/udev/rules.d/90-can.rules`)가 붙이고, 어댑터를 꽂으면
자동으로 1 Mbit/s로 올라옵니다. 평소에는 따로 올릴 필요가 없습니다.

## 2. 설치 (최초 1회)

```bash
git clone --recurse-submodules https://github.com/kchyun/robots_realtime_cvlab.git
cd robots_realtime_cvlab
uv sync
```

## 3. 실행

**시작 전에 다른 사람이 로봇을 쓰고 있지 않은지 확인하세요.** 팔로워 CAN에
패킷이 흐르고 있으면 누군가 사용 중입니다.

```bash
pgrep -af 'rr-session|lerobot'          # 실행 중인 로봇 세션
ip -s link show can_follower_l | sed -n '3,4p'   # 두 번 실행해 RX 값이 늘면 사용 중
```

### 실행 명령 요약

모든 명령은 레포 폴더에서 실행합니다. SSH 가 끊겨도 세션이 죽지 않도록
tmux 안에서 실행하세요.

```bash
cd <레포 경로>/robots_realtime_cvlab
tmux new -s <이름>_robot                # 다시 붙기: tmux attach -t <이름>_robot

# 카메라만 확인 (팔은 움직이지 않음)
uv run rr-session configs/yam/yam_cameras_cvlab.yaml

# Teleop 세션
uv run rr-session configs/yam/yam_bimanual_yam_leader_cvlab.yaml \
    --save-root /mnt/hdd1/<이름>/rr_recordings

# Inference 세션 (정책 서버를 다른 창에서 먼저 띄운 뒤, 3.3 참고)
uv run rr-session configs/yam/yam_bimanual_openpi_policy_cvlab.yaml \
    --save-root /mnt/hdd1/<이름>/rr_recordings/<정책 이름>
```

끝낼 때는 항상 TUI 에서 `q` 를 누릅니다. tmux 창을 닫거나 `tmux kill-session`
으로 끄지 마세요 ([3.6](#36-종료-방식별-동작)).

### 3.1 카메라 확인 (팔은 움직이지 않음)

```bash
uv run rr-session configs/yam/yam_cameras_cvlab.yaml
```

`http://localhost:8080` 에서 세 카메라 화면을 봅니다. 원격이면
`ssh -L 8080:localhost:8080 cvlab-local@<서버 IP>` 로 포트를 넘깁니다.

### 3.2 Teleop (리더 팔 → 팔로워 팔)

> [!CAUTION]
> **꼭 지킬 것**
>
> 1. **세션은 반드시 `q` 로 끕니다.** 터미널·tmux 를 닫거나, SSH 가 끊기거나,
>    `kill` 로 세션을 죽이면 팔이 영점으로 돌아가지 않고 **그 자리에서 바로 힘이
>    풀립니다** (팔이 떨어질 수 있음). 자세한 내용은 [3.6](#36-종료-방식별-동작).
> 2. **카메라 뷰를 절대 건드리지 않습니다.** 정책은 카메라 뷰에 생각보다
>    민감합니다. 모두가 같은 뷰를 쓰기 때문에 한 번 바뀌면 전체가 영향을 받습니다.
> 3. **로봇 영점을 함부로 바꾸지 않습니다.** action 은 초기화된 영점을 기준으로
>    측정됩니다. 영점이 바뀌면 그동안의 데이터와 정책이 무용지물이 됩니다
>    (i2rt 의 `set_zero.py` 실행 금지).

```bash
uv run rr-session configs/yam/yam_bimanual_yam_leader_cvlab.yaml \
    --save-root /mnt/hdd1/<이름>/rr_recordings
```

- 시작하면 팔로워가 2초 동안 시작 자세(관절 0, 그리퍼 열림)로 움직이고,
  이후 5초에 걸쳐 리더 자세로 따라붙습니다. **시작 전 리더 팔을 시작 자세
  근처에 두세요.**
- 종료(`q`)하면 팔로워가 2초 동안 시작 자세(영점)로 돌아간 뒤 힘이 풀립니다.
  **리더 팔은 그 자리에서 힘이 풀리므로**, `q` 를 누르기 전에 내려놓거나
  손으로 잡습니다.

### 3.3 Inference (OpenPI 정책)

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

- `--save-root` 를 빼면 config 의 `recordings/{policy_name}` 을 씁니다. 서버가
  정책 이름을 알려주지 않으면 폴더 이름이 글자 그대로 `{policy_name}` 이
  되므로, `--save-root` 를 주는 편이 좋습니다.
- 서버가 다른 컴퓨터에 있으면 config 의 `agent_kwargs.ip`, `port` 를 바꿉니다.
- 이 서버에는 아직 openpi 가 설치되어 있지 않습니다 (2026-12-21 기준). 지금
  이 장비에서 쓰는 LeRobot 정책 서버(`lerobot_bridge`)는 개인 fork 전용이라
  이 레포에는 넣지 않았습니다.
- **일시정지 상태로 시작합니다.** `space` 를 누르면 정책이 팔을 제어하기
  시작하고 녹화도 같이 시작됩니다.
- `space` 를 다시 누르면 명령만 멈춥니다(녹화는 계속). `r` 로 저장,
  `d` 로 버립니다. 240초가 지나면 자동으로 저장되고 일시정지됩니다.
- 저장 위치: `<save-root>/<날짜>/episode_*/`
- 카메라 입력은 224x224 center crop 입니다. 체크포인트의 학습 설정과 다르면
  config의 `publish_resize`, `image_topics` 를 맞추세요.

### 3.4 TUI 키

| 키 | 동작 |
|---|---|
| `r` | 녹화 시작 / 정지(저장) |
| `d` | 녹화 중인 에피소드 버리기 |
| `space` | 로봇 명령 일시정지 / 재개 |
| `q` | 종료 |

### 3.5 녹화 결과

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

### 3.6 종료 방식별 동작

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

## 4. upstream 과 다른 점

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

## 5. 문제 해결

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
| CAN 인터페이스가 DOWN | `bash scripts/setup_can_yam_bimanual_cvlab.sh` (sudo 필요, 세션이 돌고 있을 때는 금지) |
| 카메라 노드가 시작하지 못함 | 다른 프로세스가 카메라를 잡고 있는지 확인. 연결된 시리얼은 아래 명령으로 확인 |
| 시작 직후 그리퍼가 멈추거나 뜨거워짐 | 모터 7의 영점이 틀어진 것. `robot_configs/yam/cvlab/*.yaml` 주석대로 `gripper_limits` 를 다시 측정 (영점 자체는 바꾸지 않음) |
| 리더 손잡이가 위로 밀려 올라감 / 처짐 | 리더 config 의 `gravity_comp_factor` 를 조정 |
| 정책 세션 저장 폴더가 `{policy_name}` 그대로임 | 정책 서버보다 세션을 먼저 켠 것. 서버를 먼저 켜세요 |
| 노드 로그 | TUI 아래에 표시되는 `logs: /tmp/rr_logs_*` 폴더 |

연결된 RealSense 목록:

```bash
uv run python -c "import pyrealsense2 as rs; [print(d.get_info(rs.camera_info.name), d.get_info(rs.camera_info.serial_number)) for d in rs.context().query_devices()]"
```
