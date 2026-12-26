#!/usr/bin/env python3
"""Canonical cross-platform note personalization catalog; no generated UI.
Stable indices are append-only. Export identical resource bytes to both apps."""
from pathlib import Path
import json
import math

ROOT=Path(__file__).resolve().parents[1]
COVERS=[
("Alpine Horizon","Perspective and new beginnings"),
("Dewdrop","Renewal and noticing the small things"),
("Gilded Library","Learning and collected wisdom"),
("Open Skies","Curiosity and imagination"),
("Spring Blossom","Hope and fresh starts"),
("Country Cottage","Belonging and the comfort of home"),
("Quiet Tea","Rest and unhurried thought"),
("Golden Valley","Gratitude and groundedness"),
("Crescent Dream","Dreams and the quiet night"),
("Sunlit Clouds","Possibility and optimism"),
("Willow River","Flow and moving forward"),
("Autumn Path","Change and the passage of time"),
("Coastal Beacon","Guidance when the way is uncertain"),
("Lavender Dusk","Calm and reflection"),
("Snowbound Cabin","Resilience and warmth in winter"),
("Wildflower Meadow","Growth and small joys"),
("Ancient Oak","Roots and enduring strength"),
("Rainlit Window","Stillness and inward reflection"),
("Starlit Observatory","Wonder and discovery"),
("Secret Garden","Patience and care"),
]
# id/title/meaning, then light and dark background, ink, muted, accent, edge.
PALETTES=[
("parchment","Parchment","Warm pages of an old book",("F8EDDB","322719","645442","825D27","C9AF85"),("241F1A","F7E9CB","C4B49A","D7B373","725A37")),
("olive-grove","Olive Grove","Botanical olive and antique gold",("E8EAD3","29331D","52603A","53621D","B1BC88"),("20291B","F0EFD4","C1CBA2","C8D17B","60704A")),
("sage-mist","Sage Mist","Soft eucalyptus morning",("E2EFE4","233B2E","4B6957","376747","A7C6AE"),("1A2D23","E3F1DC","B1CBB7","9DCDA3","456C51")),
("golden-hour","Golden Hour","Honey-colored evening light",("FFF0BD","4B3218","72552D","7D5014","DEC477"),("34271A","FFF0C9","D5B78E","E6BB6D","785B34")),
("rosewater","Rosewater","Blush linen and garden roses",("F5E2E1","45272F","74545C","92405F","CEABB4"),("35212A","FDE5E7","D5AEB9","F2AEC0","805369")),
("lavender","Lavender Letter","Violet dusk on lavender paper",("EAE2F3","362C4B","625575","653C89","C2B4D7"),("2B2339","F1E6F9","C9B7DE","D2ACEB","695180")),
("blue-sky","Blue Sky","Open quiet airy skies",("E0ECF7","283D51","4B6177","305F91","AAC5DF"),("1D2B3C","E6F1FF","AAC6E0","9FCBF2","4A6789")),
("ocean","Ocean Ink","Sea glass and deep tide",("DDEDEB","193E42","46666A","23676C","A2C9C9"),("162E35","E1F3F2","A8CDD0","8BD5D3","426F77")),
("midnight","Midnight Blue","Quiet indigo and moonlight",("E5E9FA","2B3459","55638B","3E52A1","B4C0E7"),("1B2139","EAEFFF","BBC6E8","B8C4FF","52629B")),
("pine","Pine Forest","Deep woodland and evergreen",("DDE8D6","29432E","53694F","3B6D3E","AFC39D"),("192820","E4EFDA","B4CBA5","A6D68F","48654A")),
("terracotta","Terracotta","Sun-baked clay and earth",("F4DED0","432B24","715244","974C31","D6AB93"),("35231D","FAE3D5","D9B39D","F2AA86","88533D")),
("cocoa","Cocoa Letter","Chocolate leather and brass",("EFE1D5","3A2D26","665347","745028","C5AE99"),("2C201B","F6E6D4","CBB49A","D8AD70","6D5140")),
("pearl","Pearl","Subtle cool ivory",("F6F5F0","2C2C2A","5D5D59","615C49","C6C4BC"),("242624","F4F3EE","BEC4BC","D6D1B7","60655D")),
("slate","Slate","Cool stone and mist",("E0E4E9","29333D","566370","3E5D76","AAB7C2"),("222932","E8EDF3","B1BFCE","A4C4E0","4B6074")),
("sandstone","Sandstone","Quiet limestone and sand",("F3E9CF","3E3526","6C5C43","795C25","D4BE8E"),("30291F","F5E9CC","CBB992","D8BB7D","766548")),
("mint","Mint Garden","Fresh mint and soft sunlight",("DDF3E8","234639","4C6C5C","236C55","9DCAB7"),("193127","E2F8EA","B1D7C3","84DCB4","456F5C")),
("plum","Plum Ink","Deep aubergine and soft lilac",("ECE0EA","452C44","72596F","874969","CAABC7"),("342134","F7E6F2","D0B3CF","E9A9D4","765073")),
("burgundy","Burgundy","Vintage wine-red cloth",("F4E0DF","4A2929","765251","983D3D","D7A9A3"),("382024","FAE4E4","D5AEAA","F3A5A6","855052")),
("amber","Amber Light","A warm lantern-lit desk",("F6E7C8","46351E","6C5836","82581F","CCAF74"),("302419","F8EAC8","D4BC89","E0B96B","795B31")),
("charcoal","Charcoal","Quiet neutral graphite",("E8E6E2","2E2D2C","5C5A56","5A544D","BEB9B1"),("252426","F3F0EA","C2BEBA","CEC8BA","64615E")),
]

def lum(h):
    s=[int(h[i:i+2],16)/255 for i in (0,2,4)]
    a=[x/12.92 if x<=.04045 else ((x+.055)/1.055)**2.4 for x in s]
    return .2126*a[0]+.7152*a[1]+.0722*a[2]
def contrast(a,b):
    x,y=sorted((lum(a),lum(b)));return (y+.05)/(x+.05)
def palette(values):
    bg,ink,muted,accent,edge=values
    for fg in (ink,muted,accent):
        assert contrast(bg,fg)>=4.5,(bg,fg,contrast(bg,fg))
    return {k:'#'+v for k,v in zip(('background','ink','muted','accent','edge','secondary'),(bg,ink,muted,accent,edge,muted))}
def u16(text):return len(text.encode('utf-16-le'))//2
def template(id,title,description,note_title,sections,checklist=False):
    body='';runs=[]
    for heading,lines in sections:
        if body:body+='\n'
        if heading:
            start=u16(body);body+=heading+'\n'
            runs.append(dict(start=start,end=u16(body),key='heading',value='2'))
        body+='\n'.join(lines)
    return dict(id=id,title=title,description=description,noteTitle=note_title,body=body,checklist=checklist,runs=runs)
TEMPLATES=[
template("meeting-notes","Meeting Notes","Capture agenda, decisions and next actions.","Meeting notes",[
("Agenda",["Purpose: ","Topics: "]),("Discussion",["Key points: "]),("Decisions",["Decision: ","Reason: "]),("Follow-up",["Owner: ","Due date: ","Next step: "])]),
template("daily-planner","Daily Planner","Set today's priorities and plan your time.","Daily plan",[
("Today's focus",["Date: ","Most important outcome: "]),("Priorities",["1. ","2. ","3. "]),("Schedule",["Morning: ","Afternoon: ","Evening: "]),("Reflection",["What went well? ","What changes tomorrow? "])]),
template("weekly-review","Weekly Review","Reflect on outcomes and plan the next week.","Weekly review",[
("Wins",["What moved forward? "]),("Lessons learned",["What was difficult? ","What did I learn? "]),("Open commitments",["What remains? "]),("Next week",["Top priorities: ","One thing to improve: "])]),
template("project-plan","Project Plan","Define scope, milestones and project risks.","Project plan",[
("Objective",["Desired outcome: ","Success measure: "]),("Scope",["Included: ","Excluded: "]),("Milestones",["Milestone: ","Owner: ","Due date: "]),("Risks and dependencies",["Risk: ","Mitigation: "]),("Next steps",["Action: "])]),
template("study-notes","Study Notes","Organize class topics and test understanding.","Study notes",[
("Topic",["Course: ","Date: "]),("Key concepts",["Concept: ","Definition: ","Example: "]),("Questions",["What needs clarification? "]),("Recall practice",["Explain from memory: "]),("Review plan",["Next review: "])]),
template("reading-journal","Reading Journal","Record insights, passages and reflections.","Reading journal",[
("Book details",["Title: ","Author: ","Pages or chapter: "]),("Key idea",["Summary: "]),("Passage notes",["Page: ","My interpretation: "]),("Reflection",["How could I apply this? "])]),
template("research-brief","Research Brief","Frame a question, sources and evidence.","Research brief",[
("Research question",["Question: ","Why it matters: "]),("Evidence",["Source and date: ","Finding: "]),("Analysis",["What the evidence suggests: ","Limitations: "]),("Next inquiry",["Open question: ","Next source: "])]),
template("brainstorm","Brainstorm","Explore ideas without prematurely judging them.","Brainstorm",[
("Prompt",["Problem or opportunity: "]),("Ideas",["Idea 1: ","Idea 2: ","Idea 3: "]),("Combinations",["What could be combined? "]),("Experiments",["Smallest next experiment: "])]),
template("travel-plan","Travel Plan","Plan transport, itinerary and useful details.","Travel plan",[
("Destination",["Where: ","Dates: "]),("Transport and stay",["Transport: ","Accommodation: "]),("Itinerary",["Day 1: ","Day 2: "]),("Practical details",["Budget: ","Documents: ","Emergency contact: "])]),
template("gratitude-journal","Gratitude Journal","Notice small joys and moments of appreciation.","Gratitude journal",[
("Today",["Date: "]),("Three things I appreciate",["1. ","2. ","3. "]),("A moment to remember",["What happened? "]),("Reflection",["How can I carry this forward? "])]),
template("habit-checklist","Habit Checklist","Track editable daily habit tasks.","Habit checklist",[
("Today's habits",["Date: ","- [ ] Plan the day","- [ ] Move or stretch","- [ ] Read or learn","- [ ] Reflect before sleep"])],True),
template("grocery-list","Grocery List","Organize an editable shopping checklist.","Grocery list",[
("Shopping list",["Store or date: ","- [ ] Fresh produce","- [ ] Pantry essentials","- [ ] Fridge items","- [ ] Household supplies"])],True),
template("packing-checklist","Packing Checklist","Prepare for a trip with real tasks.","Packing checklist",[
("Before departure",["Destination: ","- [ ] Documents and tickets","- [ ] Clothes and toiletries","- [ ] Chargers and devices","- [ ] Medication and essentials","- [ ] Check home before leaving"])],True),
template("event-plan","Event Plan","Coordinate event logistics and preparation.","Event plan",[
("Details",["Event: ","Date and location: ","Expected attendance: "]),("Logistics",["Venue: ","Schedule: ","Supplies: "]),("Responsibilities",["Owner: ","Task: ","Deadline: "]),("Budget",["Estimated costs: ","Actual costs: "])]),
template("interview-notes","Interview Notes","Prepare questions and capture factual observations.","Interview notes",[
("Context",["Role or topic: ","Date: "]),("Questions",["Question 1: ","Question 2: ","Question 3: "]),("Observations",["Evidence and examples: "]),("Next steps",["Follow-up questions: "])]),
template("budget-plan","Budget Plan","Track income, planned spending and actual costs.","Budget plan",[
("Period",["Month or period: "]),("Income",["Expected: ","Actual: "]),("Expenses",["Category: ","Planned: ","Actual: "]),("Savings",["Target: ","Actual: "]),("Review",["Adjustments: "])]),
template("recipe","Recipe","Record ingredients, timings and cooking steps.","Recipe",[
("Overview",["Servings: ","Prep time: ","Cook time: "]),("Ingredients",["Ingredient and quantity: "]),("Method",["1. ","2. ","3. "]),("Notes",["Substitutions: ","Next time: "])]),
template("workout-log","Workout Log","Track activities, sets and recovery.","Workout log",[
("Session",["Date: ","Goal: "]),("Exercises",["Exercise: ","Sets / repetitions: ","Duration: "]),("Recovery",["How did I feel? ","Rest: "]),("Next session",["Adjustment: "])]),
template("learning-roadmap","Learning Roadmap","Break a skill into practical milestones.","Learning roadmap",[
("Skill and goal",["Skill: ","Target outcome: "]),("Milestones",["Milestone: ","Practice task: "]),("Resources",["Book, course or link: "]),("Progress review",["Evidence of progress: ","Next practice: "])]),
template("decision-record","Decision Record","Capture choices and reasons for future review.","Decision record",[
("Context",["What needs deciding? ","Constraints: "]),("Options",["Option A: ","Option B: ","Trade-off: "]),("Decision",["Selected option: ","Rationale: "]),("Review",["What would change this decision? ","Review date: "])]),
]
def main():
    catalog={'version':1,'covers':[dict(index=i,title=t,meaning=m) for i,(t,m) in enumerate(COVERS)],
        'themes':[dict(index=i,id=id,title=t,meaning=m,light=palette(light),dark=palette(dark)) for i,(id,t,m,light,dark) in enumerate(PALETTES)],
        'templates':TEMPLATES}
    assert all(len(catalog[k])==20 for k in ('covers','themes','templates'))
    assert len(set(t['id'] for t in TEMPLATES))==20
    rendered=(json.dumps(catalog,ensure_ascii=False,indent=2)+'\n').encode('utf-8')
    for name in ('catalogs/note-personalization.json','android/app/src/main/assets/note-personalization.json','ios/Sources/NotesCore/Resources/note-personalization.json'):
        path=ROOT/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(rendered)
    print('20 covers, 20 contrast-checked dual-theme palettes, 20 editable template definitions; canonical bytes exported.')
if __name__=='__main__':main()
