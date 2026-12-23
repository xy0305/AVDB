from pathlib import Path
import sys,subprocess,hashlib,json,plistlib,zipfile,os
root=Path(sys.argv[1]);out=Path(sys.argv[2]);e=out/'evidence-release';e.mkdir(exist_ok=True)
for p in root.rglob('*'):
 if p.name in ['embedded.mobileprovision'] or p.suffix=='.xcent':p.unlink()
app=root/'Payload/AVDB.app';pl=plistlib.loads((app/'Info.plist').read_bytes())
assert pl['CFBundleVersion']=='376' and pl['CFBundleShortVersionString']=='1.0.2'
assert pl['MinimumOSVersion']=='17.0'
assert not (app/'_CodeSignature').exists()
# Build 286: the Core ML cover super-resolution model stays bundled (CoverSR.mlmodelc).
mc=app/'CoverSR.mlmodelc'; assert (mc/'coremldata.bin').exists(), 'CoverSR.mlmodelc missing'
modelBytes=sum(f.stat().st_size for f in mc.rglob('*') if f.is_file())
metaBytes=(mc/'metadata.json').read_bytes() if (mc/'metadata.json').exists() else b''
assert b'VIPSL-PLKSR-Rep-NTIRE2026' in metaBytes, 'CoverSR.mlmodelc is not VIPSL PLKSR-Rep'
assert b'4xNomosWebPhoto_esrgan' not in metaBytes, 'old Nomos ESRGAN model still bundled'

# Build 375: voice-translation / live-subtitle feature, LiveModels, and its frameworks are removed.
assert not (app/'LiveModels').exists(), 'LiveModels must not be bundled in 376'
for forbidden in ('sensevoice-small-int8','openai_whisper-small_216MB','openai_whisper-large-v3-v20240930_turbo_632MB','nllb'):
    assert not any(app.rglob(forbidden)), f'forbidden speech/translation model present: {forbidden}'
assert not (app/'Frameworks/SherpaOnnxC.framework').exists(), 'SherpaOnnxC.framework must not be embedded in 376'
assert not (app/'Frameworks/llama.framework').exists(), 'llama.framework must not be embedded in 376'
assert not any(app.rglob('*.gguf')), 'LLM weights must not be bundled'
assert 'NSSpeechRecognitionUsageDescription' not in pl, 'NSSpeechRecognitionUsageDescription should be removed in 376'
# Build 290: the R2 app key is a build setting (Info.plist AVDBCoversKey = $(AVDB_COVERS_KEY)) injected from the
# AVDB_COVERS_KEY Actions secret. Never printed; the manifest records only presence + a short sha256 fingerprint.
ck=pl.get('AVDBCoversKey','')
env=os.environ.get('AVDB_COVERS_KEY','').strip()
if env: assert ck==env, 'AVDBCoversKey in the built Info.plist does not match the secret'
else: assert ck=='', 'no secret but a key in the plist?'
coversKey={'present':bool(ck),'length':len(ck),'sha256_8':hashlib.sha256(ck.encode()).hexdigest()[:8] if ck else None}
pl=dict(pl); pl['AVDBCoversKey']='<redacted>' if ck else ''
appBytes=sum(f.stat().st_size for f in app.rglob('*') if f.is_file())
ipa=out/'AVDB-unsigned-1.0.2-376-startup.ipa'
subprocess.run(['zip','-qry',str(ipa),'Payload'],cwd=root,check=True)
with zipfile.ZipFile(ipa) as z: assert z.testzip() is None
manifest={'file':ipa.name,'bytes':ipa.stat().st_size,'sha256':hashlib.sha256(ipa.read_bytes()).hexdigest(),'zipCRC':'PASS','plist':pl,'sourceCommit':pl['AVDBSourceCommit'],'sourceTree':pl['AVDBSourceTree'],'unsigned':True,'coverSRModelBytes':modelBytes,'liveModelsRemoved':True,'liveModelBytes':{},'appBytes':appBytes,'coversKey':coversKey}
(e/'ipa-manifest.json').write_text(json.dumps(manifest,indent=2));print(json.dumps(manifest,indent=2))
