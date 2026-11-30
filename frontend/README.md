# Т-Путешествия

Клиент для Android. На стартовом экране можно войти по email или создать аккаунт. Между запусками приложение восстанавливает сохранённую сессию.

## SDK

Установите **Flutter 3.47.6 stable** с Dart 3.13.5. Версия в `pubspec.yaml` используется локально и в CI. Для Android нужны JDK 17 или новее, Android SDK с платформой API 36 и Android SDK Command-line Tools.

Команды выполняются из `frontend/`.

```sh
flutter --version
flutter doctor -v
flutter pub get --enforce-lockfile
```

## Запуск

Подключите Android-устройство или запустите эмулятор и возьмите его идентификатор из `flutter devices`.

```sh
flutter run -d <android-device-id>
```

`API_BASE_URL` по умолчанию равен `https://t-travels-relopb.msk1.amvera.tech/`. Его можно переопределить при запуске или сборке.

```sh
flutter run -d <android-device-id> --dart-define=API_BASE_URL=https://api.example.org/
```

Шрифт Inter включён в приложение.

## Запросы к API из других фич

Получите `ApiScope.of(context)` из `lib/app/api_scope.dart` и передайте его
`client` (обычный `http.Client`) и `baseUri` в репозиторий своей фичи.
Для списка поездок используйте `baseUri.resolve('api/v1/trips')`. Клиент
принадлежит приложению.

После обновления токена клиент может один раз повторить запрос с телом в памяти
для `GET`, `HEAD`, `OPTIONS` или операции API с поддержкой
`Idempotency-Key`. Передавайте ключ в исходном запросе и сохраняйте его для
повторов той же операции. Потоковые и multipart-запросы отправляются один раз.

## Проверки

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug
```
