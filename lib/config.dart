const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.10.10.110:6001');
const deviceId = String.fromEnvironment('DEVICE_ID', defaultValue: 'kiosk-local');
const allowedNetworksEnv = String.fromEnvironment('ALLOWED_SSIDS', defaultValue: '');
