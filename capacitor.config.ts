import type { CapacitorConfig } from "@capacitor/cli";

const config: CapacitorConfig = {
  appId: "com.yournextspot.app",
  appName: "YourNextSpot",
  webDir: "client/dist",
  backgroundColor: "#0c0d0f",
  loggingBehavior: "debug",
  ios: {
    backgroundColor: "#0c0d0f",
    contentInset: "automatic",
    preferredContentMode: "mobile",
    scrollEnabled: true,
    allowsLinkPreview: false,
  },
};

export default config;
