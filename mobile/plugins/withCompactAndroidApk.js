const { withGradleProperties } = require('expo/config-plugins');

// A universal sideloadable APK contains four ABIs. Compress native libraries to
// keep its download below the existing updater's 100 MiB ceiling.
module.exports = config => withGradleProperties(config, config => {
  const key = 'expo.useLegacyPackaging';
  config.modResults = config.modResults.filter(item => item.type !== 'property' || item.key !== key);
  config.modResults.push({type:'property', key, value:'true'});
  return config;
});
