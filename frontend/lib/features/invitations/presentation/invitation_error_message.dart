import '../domain/trip_invitation.dart';

String invitationErrorMessage(InvitationFailure error) => switch (error.code) {
  'INVALID_CODE' => 'Введите 26 символов от A до Z и от 2 до 7.',
  'INVITATION_NOT_FOUND' => 'Код неверный или срок его действия истёк.',
  'OWNER_REQUIRED' => 'Код может создать только организатор поездки.',
  'TRIP_NOT_FOUND' => 'Поездка не найдена или недоступна.',
  'JOIN_BUSY' || 'HTTP_429' => 'Слишком много попыток. Попробуйте чуть позже.',
  'INVALID_ACCESS_TOKEN' || 'HTTP_401' => 'Войдите снова и повторите попытку.',
  'SESSION_STORAGE' => 'Не удалось сохранить сессию. Повторите попытку.',
  'NETWORK' => 'Проверьте подключение к интернету и повторите попытку.',
  _ => 'Не удалось выполнить запрос. Повторите попытку.',
};
