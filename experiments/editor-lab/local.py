from pathlib import Path as P
import re,shutil
def write(path,body):
 P(path+'/Package.swift').write_text('// swift-tools-version: 5.9\nimport PackageDescription\n'+body)
def lib(name,deps,targets):
 write('deps/'+name, f'let package = Package(name:"{name}",platforms:[.macOS(.v13)],products:[.library(name:"{name}",targets:["{name}"])],dependencies:[{deps}],targets:[{targets}])')
lib('CodeEditTextView','.package(path:"../TextStory"),.package(path:"../swift-collections")','.target(name:"CodeEditTextView",dependencies:["TextStory",.product(name:"Collections",package:"swift-collections"),"CodeEditTextViewObjC"]),.target(name:"CodeEditTextViewObjC",publicHeadersPath:"include")')
lib('CodeEditSymbols','','.target(name:"CodeEditSymbols")')
lib('SwiftTreeSitter','.package(path:"../tree-sitter")','.target(name:"SwiftTreeSitter",dependencies:[.product(name:"TreeSitter",package:"tree-sitter")])')
for name,dep in [('TextStory','Rearrange'),('TextFormation','TextStory'),('CodeEditLanguages','SwiftTreeSitter')]:
 p=P('deps/'+name+'/Package.swift')
 p.write_text(re.sub(r'\.package\(\s*url:[^)]*\)', '.package(path:"../'+dep+'")',p.read_text()))
shutil.copytree('CE/Sources/CodeEditSourceEditor','Sources/CodeEditSourceEditor',dirs_exist_ok=True)
write('.', '''let package = Package(name:"StudioLab", platforms:[.macOS("15.0")], dependencies:[
.package(path:"deps/CodeEditTextView"),.package(path:"deps/CodeEditLanguages"),.package(path:"deps/TextFormation"),.package(path:"deps/CodeEditSymbols")],
targets:[.target(name:"CodeEditSourceEditor",dependencies:["CodeEditTextView","CodeEditLanguages","TextFormation","CodeEditSymbols"]),
.executableTarget(name:"CodeLab",dependencies:["CodeEditSourceEditor","CodeEditTextView","CodeEditLanguages"])])''')
