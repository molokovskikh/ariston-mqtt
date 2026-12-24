# Ariston MQTT Bridge (OpenWrt & systemd)

Модульный демон-мост для трансляции статусов и управления водонагревателем Ariston через MQTT.
Вся логика работы вынесена в универсальный POSIX `sh` скрипт `ariston-mqtt.sh`, независимый от системы инициализации.

## Состав архива

* `usr/bin/ariston-mqtt.sh` — основной воркер (поллинг `GET`-команд и подписка на `SET`-топики).
* `etc/init.d/ariston-mqtt` — сервис `procd` для OpenWrt.
* `etc/config/ariston_mqtt` — конфигурационный файл UCI для OpenWrt.
* `systemd/ariston-mqtt.service` — юнит-файл для портирования на Linux с `systemd`.
* `systemd/ariston-mqtt.env` — файл переменных окружения для `systemd` (`/etc/default/ariston-mqtt`).

---

## 1. Установка на OpenWrt

### Шаг 1. Установка зависимостей
Убедитесь, что установлены клиенты Mosquitto (`mosquitto_pub` и `mosquitto_sub`), а также `curl` и `jq` (для `aristons.sh`):
```sh
opkg update
opkg install mosquitto-client-nossl curl jq
```
*(Если используется TLS-подключение к брокеру, установите `mosquitto-client-ssl`).*

### Шаг 2. Копирование файлов
Разместите основной скрипт `aristons.sh` в `/usr/bin/aristons.sh` и выдайте ему права на выполнение (`chmod +x /usr/bin/aristons.sh`), затем скопируйте файлы из архива в корень роутера (`/`):
```sh
cp usr/bin/ariston-mqtt.sh /usr/bin/ariston-mqtt.sh
cp etc/init.d/ariston-mqtt /etc/init.d/ariston-mqtt
cp etc/config/ariston_mqtt /etc/config/ariston_mqtt

chmod +x /usr/bin/ariston-mqtt.sh
chmod +x /etc/init.d/ariston-mqtt
```

### Шаг 3. Настройка
Отредактируйте `/etc/config/ariston_mqtt` (укажите IP брокера, логин/пароль и желаемые префиксы топиков):
```sh
vi /etc/config/ariston_mqtt
```

### Шаг 4. Запуск и автозагрузка
```sh
/etc/init.d/ariston-mqtt enable
/etc/init.d/ariston-mqtt start
```

Проверка логов работы сервиса:
```sh
logread -e ariston-mqtt
```

---

## 2. Портирование на systemd (Debian / Ubuntu / Armbian)

1. Установите зависимости:
   ```bash
   sudo apt update && sudo apt install -y mosquitto-clients curl jq
   ```
2. Скопируйте скрипты и юнит-файл:
   ```bash
   sudo cp usr/bin/ariston-mqtt.sh /usr/bin/ariston-mqtt.sh
   sudo chmod +x /usr/bin/ariston-mqtt.sh
   sudo cp systemd/ariston-mqtt.env /etc/default/ariston-mqtt
   sudo cp systemd/ariston-mqtt.service /etc/systemd/system/ariston-mqtt.service
   ```
3. Отредактируйте настройки в `/etc/default/ariston-mqtt` и запустите службу:
   ```bash
   sudo systemctl daemon-reload
   sudo systemctl enable --now ariston-mqtt.service
   ```
4. Просмотр логов:
   ```bash
   sudo journalctl -u ariston-mqtt.service -f
   ```

---

## 3. Карта MQTT-топиков (по умолчанию)

### Публикация состояний (`GET`, с флагом `retain`)
* `home/boiler/ariston/get/status` — общий статус
* `home/boiler/ariston/get/temp` — текущая температура
* `home/boiler/ariston/get/target` — целевая температура
* `home/boiler/ariston/get/mode` — текущий режим работы
* `home/boiler/ariston/get/raw` — полный необработанный JSON-ответ от API

### Управление (`SET`)
Отправка сообщения в соответствующий топик вызывает команду в `aristons.sh`:
* `home/boiler/ariston/set/set_temp` — payload: `55` (целевая температура)
* `home/boiler/ariston/set/set_mode` — payload: `manual` / `program` / `night` (или ID режима)
* `home/boiler/ariston/set/eco` — payload: `true` или `false`
* `home/boiler/ariston/set/power_opt` — payload: `true` или `false`
* `home/boiler/ariston/set/on` — payload: `1` (или любое непустое значение)
* `home/boiler/ariston/set/off` — payload: `1`
