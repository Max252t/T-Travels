const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://t-travels-relopb.msk1.amvera.tech/',
);

Uri get apiBaseUri {
  final uri = Uri.parse(apiBaseUrl);
  return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
}
