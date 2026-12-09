# streamdeck-keeper

맥이 잠자기에서 깨거나 독(TS4)에 다시 연결된 뒤 Stream Deck이 먹통이 되면, 자동으로 다시 살려요.

## 왜 끊기나요

- Elgato 앱은 깨어날 때, 앱이 켜질 때, 기기가 새로 꽂힐 때 기기를 한 번 열어요.
- 이때 기기가 답하지 않으면(`Read FW version: FAILED`) 앱은 기기를 버리고 다시 시도하지 않아요.
- 기기는 계속 꽂혀 있으니 "새로 꽂힘" 신호가 오지 않아요. 그래서 손으로 뽑았다 꽂을 때까지 끊긴 채로 남아요.

## 무엇을 하나요

1. 평소에는 잠들어 있어요. Elgato 앱이 자기 로그를 쓸 때만 깨어나요.
2. 앱이 켜져 있고 화면이 잠기지 않았는데 앱이 Stream Deck을 잡고 있지 않으면, 8초 더 기다려 봐요.
3. 그래도 그대로면 Stream Deck 하나만 USB에서 다시 연결한 것처럼 만들어요. 앱은 이걸 새로 꽂힌 것으로 보고 약 5초 뒤 다시 잡아요.

- 다른 USB 장치와 다른 Elgato 장치(카메라, 마이크)는 건드리지 않아요.
- 화면이 잠겼거나 디스플레이가 꺼졌을 때, 앱이 꺼져 있을 때는 아무것도 하지 않아요. 앱이 일부러 기기를 놓는 때라서요.
- 10분에 최대 3번만 다시 연결해요. 다른 이유로 앱이 기기를 못 여는 경우, 계속 반복하지 않게 하려는 거예요.

## 설치와 제거

```bash
./install.sh
```

```bash
./uninstall.sh
```

`install.sh`는 빌드해서 로그인할 때 자동으로 켜지게 해요. 다시 실행하면 업데이트돼요.

## 확인

```bash
tail ~/Library/Logs/streamdeck-keeper.log
```

```bash
"$HOME/Library/Application Support/streamdeck-keeper/streamdeck-keeper" status
```

`reset`을 붙이면 지금 바로 Stream Deck을 다시 연결해요.
