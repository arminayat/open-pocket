// https://docs.expo.dev/guides/using-eslint/
const { defineConfig } = require('eslint/config');
const expoConfig = require('eslint-config-expo/flat');
const reactNativePlugin = require('eslint-plugin-react-native');

module.exports = defineConfig([
  expoConfig,
  {
    ignores: ['dist/*', '.expo/*', 'mac/build/*'],
  },
  {
    plugins: {
      'react-native': reactNativePlugin,
    },
    rules: {
      'react/no-unescaped-entities': 'off',
    },
  },
  {
    // Runs in the Node that comes with the Claude app.
    files: ['mac/Resources/*.js'],
    languageOptions: { globals: { Buffer: 'readonly', __dirname: 'readonly' } },
  },
]);
