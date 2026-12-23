import hashlib,os,sys
def pid(s): return hashlib.md5(s.encode()).hexdigest()[:24].upper()
def make(name,files,app,team):
  L=[];A=L.append
  A('// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = { };\n\tobjectVersion = 56;\n\tobjects = {')
  for p in files: A(f'\t\t{pid(name+"b"+p)} = {{isa = PBXBuildFile; fileRef = {pid(name+"f"+p)}; }};')
  for p in files: A(f'\t\t{pid(name+"f"+p)} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "{os.path.basename(p)}"; path = "{p}"; sourceTree = SOURCE_ROOT; }};')
  I=lambda k:pid(name+'#'+k)
  if app:
    A(f'{I("icon")} = {{isa = PBXFileReference; lastKnownFileType = image.icns; path = "../Artwork/AppIcon.icns"; sourceTree = "<group>"; }};')
    A(f'{I("iconBuild")} = {{isa = PBXBuildFile; fileRef = {I("icon")}; }};')
    A(f'{I("resources")} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({I("iconBuild")},); runOnlyForDeploymentPostprocessing = 0; }};')
  resources=I("resources")+"," if app else ""
  icon=I("icon")+"," if app else ""
  prod=name+('.app' if app else '')
  A(f'\t\t{I("prod")} = {{isa = PBXFileReference; explicitFileType = {"wrapper.application" if app else chr(34)+"compiled.mach-o.executable"+chr(34)}; includeInIndex = 0; path = "{prod}"; sourceTree = BUILT_PRODUCTS_DIR; }};')
  A(f'\t\t{I("fw")} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ( ); runOnlyForDeploymentPostprocessing = 0; }};')
  A(f'\t\t{I("src")} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ( {" ".join(pid(name+"b"+p)+"," for p in files)} ); runOnlyForDeploymentPostprocessing = 0; }};')
  A(f'\t\t{I("pg")} = {{isa = PBXGroup; children = ( {I("prod")}, ); name = Products; sourceTree = "<group>"; }};')
  A(f'\t\t{I("mg")} = {{isa = PBXGroup; children = ( {" ".join(pid(name+"f"+p)+"," for p in files)} {icon} {I("pg")}, ); sourceTree = "<group>"; }};')
  pt='com.apple.product-type.'+('application' if app else 'tool')
  A(f'\t\t{I("t")} = {{isa = PBXNativeTarget; buildConfigurationList = {I("tl")}; buildPhases = ( {I("src")}, {I("fw")}, {resources} ); buildRules = ( ); dependencies = ( ); name = "{name}"; productName = "{name}"; productReference = {I("prod")}; productType = "{pt}"; }};')
  A(f'\t\t{I("p")} = {{isa = PBXProject; attributes = {{ LastUpgradeCheck = 1600; }}; buildConfigurationList = {I("pl")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = ( en, Base, ); mainGroup = {I("mg")}; productRefGroup = {I("pg")}; projectDirPath = ""; projectRoot = ""; targets = ( {I("t")}, ); }};')
  for c in ('Debug','Release'):
    A(f'\t\t{I("p"+c)} = {{isa = XCBuildConfiguration; buildSettings = {{ SDKROOT = macosx; MACOSX_DEPLOYMENT_TARGET = 14.0; SWIFT_VERSION = 5.0; SWIFT_OPTIMIZATION_LEVEL = "-O"; SWIFT_COMPILATION_MODE = wholemodule; ONLY_ACTIVE_ARCH = YES; ENABLE_USER_SCRIPT_SANDBOXING = YES; DEBUG_INFORMATION_FORMAT = dwarf; OBJROOT = "$(PROJECT_DIR)/build/work"; SYMROOT = "$(HOME)/Library/Developer/AirGripSteady"; }}; name = {c}; }};')
  sign=f'CODE_SIGN_IDENTITY = "Apple Development"; DEVELOPMENT_TEAM = {team};' if team else 'CODE_SIGN_IDENTITY = "-"; DEVELOPMENT_TEAM = "";'
  place='CONFIGURATION_BUILD_DIR = "$(HOME)/Applications/AirGripSteady";' if app else ''
  extra='GENERATE_INFOPLIST_FILE = NO; INFOPLIST_FILE = Info.plist;' if app else ''
  for c in ('Debug','Release'):
    A(f'\t\t{I("t"+c)} = {{isa = XCBuildConfiguration; buildSettings = {{ PRODUCT_NAME = "$(TARGET_NAME)"; PRODUCT_MODULE_NAME = {name.replace(" ","")}; PRODUCT_BUNDLE_IDENTIFIER = local.airgrip.{"steady" if app else name.lower()}; CODE_SIGN_STYLE = Manual; {sign} PROVISIONING_PROFILE_SPECIFIER = ""; ENABLE_HARDENED_RUNTIME = NO; ENABLE_APP_SANDBOX = NO; {place} {extra} }}; name = {c}; }};')
  A(f'\t\t{I("pl")} = {{isa = XCConfigurationList; buildConfigurations = ( {I("pDebug")}, {I("pRelease")}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};')
  A(f'\t\t{I("tl")} = {{isa = XCConfigurationList; buildConfigurations = ( {I("tDebug")}, {I("tRelease")}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};')
  A(f'\t}};\n\trootObject = {I("p")};\n}}\n')
  return '\n'.join(L)
G=['../Gesture.swift','../Natural.swift','../Express.swift','Steady.swift']
D=['Dial.swift','DialHUD.swift','Fist.swift']
C=['Camera.swift','Desktop.swift','Controller.swift']
K={'app':('AirGrip Steady',G+D+C+['UI.swift'],True),
   'dial':('DialCheck',G+D+['DialCheck.swift'],False),
   'check':('ReplayCheck',G+['Fist.swift','ReplayCheck.swift'],False),
   'tests':('SteadyTests',G+D+C+['Tests.swift'],False)}
n,fl,app=K[sys.argv[1]]
for x in fl: assert os.path.exists(x),x
open(sys.argv[2],'w').write(make(n,fl,app,sys.argv[3] if len(sys.argv)>3 else ''))
print('wrote',n)
