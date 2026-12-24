// Adds what lives outside the app's window: the control for Control Center, the Lock Screen, the Action button and Apple
// Watch, the Live Activity while the Pocket records, and the actions for Shortcuts and Siri. The Swift files stay in
// `modules/pocket-recorder`; the generated Xcode project only refers to them.
const fs = require('fs');
const path = require('path');
const { withDangerousMod, withInfoPlist, withXcodeProject } = require('expo/config-plugins');

const NAME = 'OpenPocketControls';
const FILES = '../modules/pocket-recorder';
const EXTENSION_FILES = [
  `${FILES}/controls/OpenPocketControls.swift`,
  `${FILES}/ios/RecordingActivityAttributes.swift`,
];
/** iOS runs the actions in the app, but the extension's buttons have to know them too. */
const SHARED_FILES = [`${FILES}/controls/OpenPocketIntents.swift`];
const APP_FILES = [`${FILES}/controls/OpenPocketShortcuts.swift`];

const infoPlist = config => `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleDisplayName</key><string>${config.name}</string>
	<key>CFBundleExecutable</key><string>$(EXECUTABLE_NAME)</string>
	<key>CFBundleIdentifier</key><string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleName</key><string>$(PRODUCT_NAME)</string>
	<key>CFBundlePackageType</key><string>$(PRODUCT_BUNDLE_PACKAGE_TYPE)</string>
	<key>CFBundleShortVersionString</key><string>${config.version}</string>
	<key>CFBundleVersion</key><string>${config.ios.buildNumber}</string>
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
	</dict>
</dict>
</plist>
`;

// Apple wants the extension's version and build number to equal the app's, so the file is written every time.
const withExtensionInfo = config => withDangerousMod(config, ['ios', mod => {
  const folder = path.join(mod.modRequest.platformProjectRoot, NAME);
  fs.mkdirSync(folder, { recursive: true });
  fs.writeFileSync(path.join(folder, 'Info.plist'), infoPlist(mod));
  return mod;
}]);

const withExtensionTarget = config => withXcodeProject(config, mod => {
  const project = mod.modResults;
  if (project.pbxTargetByName(NAME)) return mod;
  const { objects } = project.hash.project;
  // The template has no second target, and `addTarget` skips the dependency silently without these.
  objects.PBXTargetDependency ??= {};
  objects.PBXContainerItemProxy ??= {};

  const app = project.getFirstTarget().uuid;
  const target = project.addTarget(NAME, 'app_extension', NAME, `${mod.ios.bundleIdentifier}.controls`).uuid;
  for (const [type, name] of [['PBXSourcesBuildPhase', 'Sources'], ['PBXFrameworksBuildPhase', 'Frameworks'], ['PBXResourcesBuildPhase', 'Resources']]) {
    project.addBuildPhase([], type, name, target);
  }

  const { uuid: group, pbxGroup } = project.addPbxGroup([], NAME);
  // Without this the writer puts the files into a folder called "undefined".
  delete pbxGroup.path;
  project.addToPbxGroup(group, project.getFirstProject().firstProject.mainGroup);
  const add = (file, owner) => project.addSourceFile(file, { target: owner }, group);
  EXTENSION_FILES.forEach(file => add(file, target));
  APP_FILES.forEach(file => add(file, app));
  for (const file of SHARED_FILES) {
    // The same file once more, for the app.
    const again = { ...add(file, target), uuid: project.generateUuid(), target: app };
    project.addToPbxBuildFileSection(again);
    project.addToPbxSourcesBuildPhase(again);
  }

  for (const configuration of Object.values(project.pbxXCBuildConfigurationSection())) {
    if (configuration.buildSettings?.PRODUCT_NAME !== `"${NAME}"`) continue;
    Object.assign(configuration.buildSettings, {
      APPLICATION_EXTENSION_API_ONLY: 'YES',
      CODE_SIGN_STYLE: 'Automatic',
      DEVELOPMENT_TEAM: mod.ios.appleTeamId,
      INFOPLIST_FILE: `${NAME}/Info.plist`,
      IPHONEOS_DEPLOYMENT_TARGET: '16.4',
      SWIFT_VERSION: '5.0',
      TARGETED_DEVICE_FAMILY: '1',
    });
  }
  return mod;
});

module.exports = function withControls(config) {
  config = withInfoPlist(config, mod => {
    mod.modResults.NSSupportsLiveActivities = true;
    return mod;
  });
  return withExtensionTarget(withExtensionInfo(config));
};
