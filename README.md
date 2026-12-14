# Стата — карточка в CanvasTTY

Живая статистика: **ПК** (CPU, занято/всего RAM, температуры, GPU) + **сервер llmsrv** (4× V100: temp/Вт/%, loadavg, температура CPU). Обновление раз в секунду. В шапке — бейдж **ON/OFF**: отвечает ли `stats-server.ps1`.

## Как это работает

- `stats-server.ps1` — маленький HTTP-сервер на `http://127.0.0.1:8791` (только localhost).
  - `/` — карточка (`index.html`), `/api/stats` — JSON.
  - Данные читает из файлов `%TEMP%\opencode\sysstats-*.txt` (те же, что у десктоп-виджета).
  - Если данные устарели (>8 c) — сам поднимает сборщики (CPU/RAM/nvidia-smi локально, SSH на llmsrv).
- `index.html` + `card.js` — тёмная компактная карточка, опрашивает API раз в секунду. JS вынесен в отдельный файл: CSP карточек CanvasTTY (`script-src 'self' canvastty-plugin://host`, без `unsafe-inline`) не пускает инлайн-скрипты.
- `canvastty.plugin.json` — манифест плагина CanvasTTY (canvas-app). Permission `network` нужен: он открывает `connect-src` для `http://127.0.0.1:*` (иначе fetch режется CSP).

## Размер карточки

- `minSize` в манифесте: **170×200**, `defaultSize`: 200×280.
- ВАЖНО: при включённом **snapToGrid** (настройка CanvasTTY) рендерер клампит размер любой не-mascot карточки снизу **420×260** — `minSize` игнорируется, карточку «не уменьшить вбок». Поэтому `snapToGrid: false` в `settings.json` CanvasTTY (на канвасе только эта карточка — сетка ей не нужна). После смены манифеста/настройки — перезапуск CanvasTTY.

## Запуск на ПК

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File E:\proekt\sysstats-web\stats-server.ps1
```

Карточка: открыть `http://127.0.0.1:8791/` в браузере или добавить как плагин в CanvasTTY (см. ниже).

## Установка в CanvasTTY как плагин (через GitHub)

1. Открой https://github.com/new — создай **новый** репозиторий.
   - Имя: `sysstats-web` (или как хочешь).
   - **Private** (приватный — виден только тебе).
   - Без README/gitignore (загрузим папку целиком).
2. На странице репозитория: **uploading an existing file** → перетащи **все 5 файлов** из папки `sysstats-web` (в корне, не в подпапке):
   - `canvastty.plugin.json`
   - `index.html`
   - `card.js`
   - `stats-server.ps1`
   - `README.md`
   → **Commit changes**.
3. В CanvasTTY добавь плагин по URL репозитория:
   `https://github.com/90afil-arch/uxadi`
   (CanvasTTY скачает его как zip и поставит в `plugins\`.)
   Если CanvasTTY не умеет ставить приватные репо — сделай репозиторий **Public** (Settings → Danger zone → Change visibility).
4. В CanvasTTY появится карточка **Стата** — добавь её на холст.

> Важно: карточка ходит по `127.0.0.1:8791`, поэтому `stats-server.ps1` должен работать **на том же ПК**, где открыт CanvasTTY.

## Файлы данных (формат)

| Файл | Пример | Кто пишет |
|---|---|---|
| `sysstats-local.txt` | `36\|48,5\|63,9\|37\|32` (cpu%, free ГБ, total ГБ, gpuTemp, gpuUtil) | виджет / сервер |
| `sysstats-cpu.txt` | `cpuTemp\|46.6` | cpu-collector (админ) |
| `sysstats-remote.txt` | `GPU:0,44,134,100;...`\|`LA:6.59`\|`CT:46000` | виджет / сервер |
