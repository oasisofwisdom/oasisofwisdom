// Keep simulator builds separate from the live update channel and analytics.
module.exports = ({ config }) => {
  if (process.env.OASIS_IOS_SIMULATOR !== '1') return config;
  return {
    ...config,
    updates: {
      ...config.updates,
      requestHeaders: { ...config.updates?.requestHeaders, 'expo-channel-name': 'ios-preview' },
    },
    extra: { ...config.extra, simulatorPreview: true },
  };
};
