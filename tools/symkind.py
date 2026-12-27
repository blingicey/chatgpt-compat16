"""Classify an imported symbol as 'data' (descriptor / metadata / witness table: can only be NULL or real)
or 'func' (code: can be a trap stub) or 'asyncfp' (async function pointer record)."""
import re

# Swift mangling suffixes of data entities
DATA_SUFFIX = ('Mn', 'Mp', 'Mc', 'Mf', 'MV', 'Tq', 'Tb', 'Tl', 'TL', 'Tn', 'WP', 'Wp', 'WC', 'CN', 'MXX', 'MXE',
               'QOMQ', 'Wvd', 'Mm', 'Mo', 'Mq')

def kind(sym):
    if sym.startswith(('_OBJC_', '_SKAdNetworkCoarseConversionValue')) or sym in ('_UIAccessibilityTraitToggleButton', '__swiftImmortalRefCount'):
        return 'data'
    if not sym.startswith('_$s'):
        # C: constants exported as data (k*, NS string constants, ...) vs functions
        if re.match(r'^_(k[A-Z]|UI[A-Z]\w*(Key|Name|Notification|Type\w*|AutoFill|Identifier)$|[A-Z]{2,}\w*(Key|Domain|Notification|Name)$)', sym):
            return 'data'
        if re.match(r'^_(AS|WK|AVAudioApplication)\w*(Kind|Preference|Scope|Domain|Transport|Type|Key|Notification)\w*$', sym):
            return 'data'
        return 'func'
    if sym.endswith('Tu'):
        return 'asyncfp'
    if sym.endswith('N') and not sym.endswith(('FN', 'tN')):
        return 'data'
    if sym.endswith(DATA_SUFFIX):
        return 'data'
    return 'func'
