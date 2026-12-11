import '../domain/auth_failure.dart';

String authErrorMessage(AuthFailure failure) => switch (failure.code) {
  'NETWORK' => 'Не удалось подключиться. Проверьте интернет и повторите.',
  'INVALID_CREDENTIALS' => 'Неверный email или пароль.',
  'EMAIL_ALREADY_REGISTERED' => 'Аккаунт с таким email уже существует.',
  'INVALID_ACCESS_TOKEN' || 'INVALID_REFRESH_TOKEN' =>
    'Не удалось подтвердить сессию. Повторите или войдите заново.',
  'UNSUPPORTED_IMAGE_MEDIA' => 'Выберите фото в формате JPEG или PNG.',
  'REQUEST_TOO_LARGE' => 'Размер фото или данных превышает допустимый лимит.',
  'AUTH_BUSY' ||
  'REGISTRATION_BUSY' ||
  'IMAGE_BUSY' => 'Слишком много запросов. Попробуйте чуть позже.',
  'INVALID_REQUEST' => 'Проверьте введённые данные.',
  'SESSION_STORAGE' => 'Не удалось обновить данные сессии на устройстве.',
  _ => 'Не удалось выполнить запрос. Попробуйте ещё раз.',
};
