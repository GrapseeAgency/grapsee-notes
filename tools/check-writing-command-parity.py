#!/usr/bin/env python3
"""Strict source-level check of the two native shared formatting registries.

Run from any directory. No SDK, network, or generated app required. This checks
declared effects, not native rendering or behavioral/device acceptance.
Unknown registry grammar intentionally fails rather than silently dropping rows.
"""
from collections import Counter
from pathlib import Path
import argparse
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
ANDROID = "android/app/src/main/java/com/grapsee/notes/RichTextCore.kt"
IOS = "ios/Sources/NotesCore/RichTextCore.swift"
STR = r'"([^"\\]*)"'

def require(test, message):
    if not test:
        raise ValueError(message)

def match(pattern, text):
    m = re.fullmatch(pattern, text)
    require(m is not None, "Unrecognized registry expression: " + text)
    return m.groups()

def compact(text):
    return re.sub(r'"[^"\\]*"|\s+', lambda m: m[0] if m[0].startswith('"') else '', text)

def source_part(source, start, end):
    require(source.count(start) == 1, "Missing or duplicate registry marker: " + start)
    return source.split(start, 1)[1].split(end, 1)[0]

def extract(source, swift):
    rows = []
    def add(id, label, category, key, value):
        rows.append((id, label, category, key, value))
    if swift:
        body = source_part(source, "let richCommands: [RichCommand] = {", "return commands")
        body = source_part(body, "func add(", "    let shades")
        body = body.split("commands.append(RichCommand(id:id,label:label,category:category,key:key,value:value))", 1)[1].lstrip()
        require(body.startswith("}"), "Swift append wrapper changed")
        lines = re.sub(r"\{\s*\n\s*(add\([^\n]+\))\s*\n\s*\}", r"{\1}", body[1:]).strip().splitlines()
        palette = source_part(source, "let shades = [", "    for (hue,hexes)")
        palette_rows = re.findall(r'\('+STR+','+STR+r'\)', palette)
        expected_suffix = '''for(hue,hexes)inshades{for(index,hexPart)inhexes.split(separator:" ").enumerated(){lethex=String(hexPart),value="#"+hex.uppercased()letname=hue+" "+String((index+2)*100)add("color-"+hex,name,"Text color","color",value)add("highlight-"+hex,name+" highlight","Highlight","highlight",value)}}'''
        actual_suffix = "for (hue,hexes)" + source_part(source, "for (hue,hexes)", "    return commands")
        require(compact(actual_suffix) == expected_suffix, "Swift color generation changed; audit extractor")
        paragraphs = re.findall(STR, source_part(source, "static let paragraphKeys: Set<String> = [", "]"))
    else:
        body = source_part(source, "val richCommands:List<RichCommand> = buildList {", "    shades.forEach")
        lines = body.strip().replace('\n        .forEach', '.forEach').splitlines()
        palette = source_part(source, "private val shades=linkedMapOf(", "\n)")
        palette_rows = re.findall(STR+r'\s+to\s+'+STR, palette)
        expected_suffix = '''shades.forEach{(hue,values)->values.split(' ').forEachIndexed{i,hex->valvalue="#"+hex.uppercase(Locale.ROOT)valname=hue+" "+((i+2)*100)add(RichCommand("color-"+hex,name,"Text color","color",value))add(RichCommand("highlight-"+hex,name+" highlight","Highlight","highlight",value))}}}'''
        actual_suffix = "shades.forEach" + source_part(source, "shades.forEach", "private val commandsById")
        # compact preserves double-quoted strings; the Kotlin separator is a char.
        require(compact(actual_suffix) == expected_suffix.replace("split(' ')", "split('')"), "Kotlin color generation changed; audit extractor")
        paragraphs = re.findall(STR, source_part(source, "val richParagraphKeys=setOf(", ")"))
    for raw in lines:
        line = compact(raw)
        if not line:
            continue
        # Literal commands are fully extracted, including their category and effect.
        direct = r'add\('+','.join([STR]*5)+r'\)' if swift else r'add\(RichCommand\('+','.join([STR]*5)+r'\)\)'
        if re.fullmatch(direct, line):
            add(*match(direct,line)); continue
        # Recognize exact generation expressions, but extract their actual inputs.
        if swift:
            if line.startswith('for(id,label)in['):
                items, expr = match(r'for\(id,label\)in\[(.*)\]\{(.*)\}',line)
                pairs = re.findall(r'\('+STR+','+STR+r'\)',items)
                require(items == ','.join(f'("{a}","{b}")' for a,b in pairs), "Swift pair list changed")
                if expr == 'add(id,label,"Text style",id,"true")':
                    for a,b in pairs:add(a,b,"Text style",a,"true")
                elif expr == 'add("font-"+id,label,"Font","font",id)':
                    for a,b in pairs:add("font-"+a,b,"Font","font",a)
                else:raise ValueError("Unknown Swift pair expression: "+expr)
                continue
            if re.fullmatch(r'for(size|level)in\d+\.\.\.\d+\{.*\}',line):
                variable,lo,hi,expr=match(r'for(size|level)in(\d+)\.\.\.(\d+)\{(.*)\}',line)
            elif line.startswith('foralignmentin['):
                items,expr=match(r'foralignmentin\[(.*)\]\{(.*)\}',line)
                require(expr=='add("align-"+alignment,"Align "+alignment,"Paragraph","align",alignment)',"Swift align expression changed")
                require(items==','.join(f'"{s}"' for s in re.findall(STR,items)),"Swift align values changed")
                for a in re.findall(STR,items):add("align-"+a,"Align "+a,"Paragraph","align",a)
                continue
            else:raise ValueError("Unrecognized Swift registry expression: "+line)
        else:
            if line.startswith('listOf('):
                items,expr=match(r'listOf\((.*)\)\.forEach\{(.*)\}',line)
                if expr.startswith('(id,label)->'):
                    pairs=re.findall(STR+'to'+STR,items)
                    require(items==','.join(f'"{a}"to"{b}"' for a,b in pairs),"Kotlin pair list changed")
                    if expr=='(id,label)->add(RichCommand(id,label,"Text style",id,"true"))':
                        for a,b in pairs:add(a,b,"Text style",a,"true")
                    elif expr=='(id,label)->add(RichCommand("font-"+id,label,"Font","font",id))':
                        for a,b in pairs:add("font-"+a,b,"Font","font",a)
                    else:raise ValueError("Unknown Kotlin pair expression: "+expr)
                else:
                    require(expr=='add(RichCommand("align-"+it,"Align "+it,"Paragraph","align",it))',"Kotlin align expression changed")
                    require(items==','.join(f'"{s}"' for s in re.findall(STR,items)),"Kotlin align values changed")
                    for a in re.findall(STR,items):add("align-"+a,"Align "+a,"Paragraph","align",a)
                continue
            lo,hi,expr=match(r'\((\d+)\.\.(\d+)\)\.forEach\{(.*)\}',line)
            variable='it'
        templates = (
            ("size","Size","", " pt"),("heading","Paragraph","Heading ",""),
            ("indent","Paragraph","Indent level ",""),
        )
        # Require exact semantics for every dynamic range, not just its size.
        for key,category,prefix,suffix in templates:
            v=f'String({variable})' if swift else 'it.toString()'
            label=f'"{prefix}"+{v}' if prefix else f'{v}+"{suffix}"'
            ident=f'"{key}-"+{v}' if swift else f'"{key}-"+it'
            if not swift and prefix:label=f'"{prefix}"+it'
            args=f'{ident},{label},"{category}","{key}",{v}'
            if expr==(f'add({args})' if swift else f'add(RichCommand({args}))'):
                for n in range(int(lo),int(hi)+1):add(f'{key}-{n}',f'{prefix}{n}{suffix}',category,key,str(n))
                break
        else:raise ValueError("Unrecognized range expression: "+expr)
    require(len(palette_rows)==13, "Expected 13 actual hues")
    for hue,colors in palette_rows:
        require(len(colors.split())==8,"Expected eight shades for "+hue)
        for i,hex in enumerate(colors.split()):
            require(re.fullmatch("[0-9a-f]{6}",hex),"Invalid shade "+hex)
            name=f"{hue} {(i+2)*100}"
            add("color-"+hex,name,"Text color","color","#"+hex.upper())
            add("highlight-"+hex,name+" highlight","Highlight","highlight","#"+hex.upper())
    return rows,set(paragraphs)

def validate(a,b,require_callout=False,require_opening_lead=False):
    for rows,paragraphs in (a,b):
        require(len({r[0] for r in rows})==len(rows),"Duplicate command ID")
        require(len({(r[3],r[4]) for r in rows})==len(rows),"Duplicate effect")
        for id,_,category,key,value in rows:
            if key in {"color","highlight"}:
                require(id==key+"-"+value.removeprefix("#").lower(),"Swapped shade ID/effect: "+id)
            elif key in {"font","size","heading","align","indent"}:
                require(id==key+"-"+(value if value else "reset"),"Swapped preset ID/effect: "+id)
            elif key=="list":
                require(id==value and value in {"bullet","numbered"},"Swapped list ID/effect: "+id)
            elif key=="clear":
                require(id=="clear-formatting" and value=="","Incorrect clear formatting action")
            else:
                require(id==key and value=="true","Incorrect toggle effect: "+id)
        require("link" not in {r[3] for r in rows},"Parameterized URL action must not inflate preset count")
        require({r[3] for r in rows if r[2]=="Paragraph"}==paragraphs,"Paragraph scope mismatch")
        require(Counter(r[3] for r in rows)["color"]==104 and Counter(r[3] for r in rows)["highlight"]==104,"Color count mismatch")
    require(a[1]==b[1],f"Paragraph keys differ: {a[1]^b[1]}")
    left,right={r[0]:r[1:] for r in a[0]},{r[0]:r[1:] for r in b[0]}
    require(left==right,"Registry mismatch: "+str([(k,left.get(k),right.get(k)) for k in sorted(left.keys()|right.keys()) if left.get(k)!=right.get(k)][:10]))
    require(len(left)==266+int("callout" in a[1])+int("lead-word" in left),"Unexpected preset count; audit new commands")
    if "lead-word" in left:require(left["lead-word"]==("Opening lead","Text style","lead-word","true"),"Incorrect opening-word effect")
    if require_opening_lead:require("lead-word" in left,"Missing required opening-word effect")
    if "callout" in a[1]:require(left.get("callout")==("Callout","Paragraph","callout","true"),"Incorrect callout effect")
    if require_callout:require("callout" in a[1],"Missing required paragraph callout")
    return len(left)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root",type=Path,default=ROOT)
    parser.add_argument("--android",type=Path,help="Override Android source path")
    parser.add_argument("--ios",type=Path,help="Override iOS source path")
    parser.add_argument("--require-callout",action="store_true")
    parser.add_argument("--require-opening-lead",action="store_true")
    parser.add_argument("--self-test",action="store_true")
    opts=parser.parse_args()
    android=(opts.android or opts.root/ANDROID).read_text()
    ios=(opts.ios or opts.root/IOS).read_text()
    a,b=extract(android,False),extract(ios,True)
    count=validate(a,b,opts.require_callout,opts.require_opening_lead)
    if opts.self_test:
        for changed in (ios.replace('"quote","Quote","Paragraph","quote","true"','"quote","Quote","Paragraph","quote","false"'),ios.replace('"bullet","Bullet list","Paragraph","list","bullet"','"bullet","Bullet list","Paragraph","list","numbered"')):
            require(changed!=ios,"Regression fixture failed to mutate source")
            try:validate(a,extract(changed,True),opts.require_callout,opts.require_opening_lead)
            except ValueError:pass
            else:raise ValueError("Self-test accepted a mismatched or duplicated effect")
        print("Self-test: rejected changed value and duplicate effect")
    resets=sum(not r[4] for r in a[0])
    print(f"PASS: {count} shared entries (208 color/highlight variants; {count-208-resets} other style variants; {resets} reset actions). URL/media/history actions excluded; no native rendering claim.")

if __name__=="__main__":
    try:main()
    except (ValueError,OSError,IndexError) as error:
        print("FAIL:",error,file=sys.stderr);sys.exit(1)
