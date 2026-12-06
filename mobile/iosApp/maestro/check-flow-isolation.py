#!/usr/bin/env python3
"""Isolation guards over the Maestro flows (comments are dropped by the YAML parser, so they never count as steps).

Usage: check-flow-isolation.py [maestro-dir]   (default: the directory of this script)

 - Clean start: a flow's first step (an env `assertTrue` aside) is a `launchApp` with clearState and clearKeychain,
   or an unconditional `runFlow` to a flow whose own first step is clean. Flows share one simulator and one run, so
   any step before that launch, a conditional launch, or a bare launch lets the previous flow's state leak in.
 - Login tag: a flow that needs the QA account (`E2E_*` anywhere in it, its onFlowStart/onFlowComplete hooks, or any
   flow it runs, however deep) carries the `e2e` tag, or run.sh cannot filter it out when the credentials are unset.
"""
import glob
import os
import sys

try:
    import yaml
except ImportError:
    sys.exit('check-flow-isolation: PyYAML is required (python3 -m pip install pyyaml)')

root = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))


def load(path):
    docs = [d for d in yaml.safe_load_all(open(path)) if d is not None]
    header = docs[0] if docs and isinstance(docs[0], dict) else {}
    steps = docs[1] if len(docs) > 1 and isinstance(docs[1], list) else []
    return header, steps


flows = {os.path.basename(p): load(p) for p in glob.glob(os.path.join(root, 'flows', '*.yaml'))}
subs = {os.path.basename(p): load(p) for p in glob.glob(os.path.join(root, 'subflows', '*.yaml'))}
table = {**flows, **subs}


def walk(node):
    """Every node of a parsed YAML tree."""
    yield node
    if isinstance(node, dict):
        for v in node.values():
            yield from walk(v)
    elif isinstance(node, list):
        for v in node:
            yield from walk(v)


def referenced(header, steps):
    """Basenames of the flow files run by any runFlow in the header hooks or the steps (inline commands included)."""
    names = []
    for n in walk([header, steps]):
        if isinstance(n, dict) and 'runFlow' in n:
            rf = n['runFlow']
            target = rf if isinstance(rf, str) else (rf or {}).get('file')
            if isinstance(target, str):
                names.append(os.path.basename(target))
    return names


def uses_e2e(item, seen=()):
    header, steps = item
    if any(isinstance(n, str) and 'E2E_' in n for n in walk([header, steps])):
        return True
    return any(n not in seen and n in table and uses_e2e(table[n], seen + (n,)) for n in referenced(header, steps))


def first_step_clean(steps, seen=()):
    for step in steps:
        if isinstance(step, dict) and 'assertTrue' in step:
            continue
        if not isinstance(step, dict):
            return False
        if 'launchApp' in step:
            la = step['launchApp']
            return isinstance(la, dict) and la.get('clearState') is True and la.get('clearKeychain') is True
        if 'runFlow' in step:
            rf = step['runFlow']
            if isinstance(rf, dict) and rf.get('when'):
                return False
            target = os.path.basename(rf if isinstance(rf, str) else (rf or {}).get('file') or '')
            return target in table and target not in seen and first_step_clean(table[target][1], seen + (target,))
        return False
    return False


bad = False
for name in sorted(flows):
    header, steps = flows[name]
    if not first_step_clean(steps):
        print('FAIL flows/%s: first step is not a launch that clears state and keychain' % name)
        bad = True
    tags = header.get('tags') or []
    if uses_e2e(flows[name]) and 'e2e' not in tags:
        print('FAIL flows/%s: uses the E2E account (directly or through a flow it runs) but has no e2e tag' % name)
        bad = True
sys.exit(1 if bad else 0)
