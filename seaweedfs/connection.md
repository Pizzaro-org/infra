# Подключение к S3

Будущие клиенты SDK используют S3 API: endpoint `http://seaweedfs-all-in-one.pizzaro.svc:8333`, регион `us-east-1`, адресация path-style. Endpoint и учётные данные задаются через конфигурацию окружения.

- media-service: бакет `pizzaro-files`, отдельный Secret для роли files.
- Резервные копии PostgreSQL: бакет `pizzaro-postgres-backups`, отдельный Secret для роли backups.

Роли и доступ к своим бакетам задаёт `credentials.py`. Значения ключей передаются через Kubernetes Secrets и не хранятся в коде. В данных приложения храните ключ объекта без URL; URL формируйте при обращении к хранилищу.

Для Yandex Object Storage используйте endpoint `https://storage.yandexcloud.net` и регион `ru-central1`. Создайте новые ключи доступа и глобально уникальные имена бакетов. Перенос существующих объектов выполняется отдельно.

| Переменная | SeaweedFS | Yandex Object Storage |
|---|---|---|
| S3_ENDPOINT | http://seaweedfs-all-in-one.pizzaro.svc:8333 | https://storage.yandexcloud.net |
| S3_REGION | us-east-1 | ru-central1 |
| S3_PATH_STYLE | true | true |
| S3_BUCKET | pizzaro-files | имя целевого бакета |

AWS_ACCESS_KEY_ID и AWS_SECRET_ACCESS_KEY для media-service берутся из pizzaro-s3-files, для PostgreSQL из pizzaro-s3-backups. Переносите объекты с сохранением ключей и переключайте настройки после сверки содержимого.
Пример для поля env контейнера приложения — [media-env.yaml](media-env.yaml). Это фрагмент конфигурации.
