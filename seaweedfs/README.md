# SeaweedFS для локальной разработки

Один под в namespace pizzaro, S3 на порту 8333, один PVC standard на 5 GiB для данных и метаданных. Это общая ёмкость двух бакетов. Удаление Kind или PVC может уничтожить данные. Бакет в этом же кластере не защищает от потери узла. Расписание резервного копирования PostgreSQL здесь не настраивается.

## Установка из корня infra

Нужны Python 3, kubectl, Helm и существующий namespace pizzaro.

```bash
python3 seaweedfs/credentials.py
helm --kube-context kind-pizzaro -n pizzaro upgrade --install seaweedfs seaweedfs \
  --repo https://seaweedfs.github.io/seaweedfs/helm --version 4.59.0 \
  -f seaweedfs/values.yaml --wait --timeout 5m
```

Скрипт сохраняет существующие ключи. Не удаляйте Secrets при обновлении. Если Kind не может скачать образ через прокси, для локального узла amd64 перед установкой выполните

```bash
docker pull --platform linux/amd64 chrislusf/seaweedfs:4.59
docker save --platform linux/amd64 chrislusf/seaweedfs:4.59 | docker exec -i pizzaro-control-plane ctr -n k8s.io images import --platform linux/amd64 -
```

## Проверка

Из корня infra выполните `bash seaweedfs/check.sh`. Нужны AWS CLI v2, curl, openssl и свободный локальный порт 18333. Скрипт создаёт временный объект в каждом бакете, сравнивает содержимое, удаляет объект и проверяет отказ в просмотре соседнего бакета.

[Настройки клиентов и перенос данных](connection.md). Сетевые интерфейсы служебных компонентов доступны внутри локального кластера. Не публикуйте их через Ingress.
