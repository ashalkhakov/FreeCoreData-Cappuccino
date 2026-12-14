#!/usr/bin/env node
/*
 * xctest2ojtest.js
 * FreeCoreData for Cappuccino
 *
 * Turns one of FreeCoreData's XCTest files into the first draft of an
 * OJTest file. It does the bulk that is mechanical (assertions, NS to CP,
 * declarations, blocks, literals) and marks what a person has to finish
 * with "// TRANSLATE:" on the line above.
 *
 *   node Scripts/xctest2ojtest.js ../gnustep-coredata/Tests/FooTests.m > Tests/FooTest.j
 */

"use strict";

const fs = require("fs");
const path = require("path");

if (process.argv.length < 3)
{
    console.error("usage: xctest2ojtest.js <XCTest file.m>");
    process.exit(2);
}

let source = fs.readFileSync(process.argv[2], "utf8").replace(/^[ \t]*#\s*include\s*<[^>\n]*>.*\n/gm, "");

const dynamicProperties = new Set(), synthesizedProperties = new Set();

/* A file's own header holds its classes' interfaces: read with it, less
   what only declares (extern constants, function prototypes). */
(function()
{
    const header = process.argv[2].replace(/\.m$/, ".h");

    if (header !== process.argv[2] && fs.existsSync(header))
        source = fs.readFileSync(header, "utf8")
            .replace(/^[ \t]*#import .*\n/gm, "")
            .replace(/^(?:extern\b|[A-Za-z_][\w\s\*]*\b\w+\s*\([^)]*\)\s*;).*\n/gm, "") + "\n" + source;
})();

source.replace(/^[ \t]*@dynamic\s+([^;\n]*);/gm, (all, names) =>
    names.split(",").forEach(name => dynamicProperties.add(name.trim())));

/* The arguments of the macro call whose "(" is at `open`, split at top-level commas. */
function macroArguments(text, open)
{
    const parts = [];
    let depth = 0, start = open + 1, inString = false, index = open;

    for (; index < text.length; index++)
    {
        const c = text[index];

        if (inString)
        {
            if (c === "\\")
                index++;
            else if (c === "\"")
                inString = false;

            continue;
        }

        if (c === "\"")
            inString = true;
        else if (c === "(" || c === "[" || c === "{")
            depth++;
        else if (c === ")" || c === "]" || c === "}")
        {
            if (--depth === 0)
            {
                parts.push(text.slice(start, index).trim());
                return { parts: parts.filter(part => part.length), end: index + 1 };
            }
        }
        else if (c === "," && depth === 1)
        {
            parts.push(text.slice(start, index).trim());
            start = index + 1;
        }
    }

    return null;
}

/* A failure message survives only when it is one plain string; a format with arguments is dropped. */
function message(parts, count)
{
    return parts.length === count + 1 && /^@?"/.test(parts[count]) ? " message:" + parts[count] : "";
}

const zero = /^\s*(?:\(\w+\)\s*)?(0|NO)(?:[uUlL]*|\.0)\s*$/;
const assertions = {
    XCTAssertTrue: p => `[self assertTrue:${p[0]}${message(p, 1)}]`,
    XCTAssert: p => `[self assertTrue:${p[0]}${message(p, 1)}]`,
    XCTAssertFalse: p => `[self assertFalse:${p[0]}${message(p, 1)}]`,
    XCTAssertNil: p => `[self assertNull:${p[0]}${message(p, 1)}]`,
    XCTAssertNotNil: p => `[self assertNotNull:${p[0]}${message(p, 1)}]`,
    /* a message to nil answers nil, not 0: what is compared with 0 or NO is nil at worst that */
    XCTAssertEqual: p => zero.test(p[1]) ? `[self assert:${p[1].match(zero)[1]} equals:(${p[0]}) || ${p[1].match(zero)[1]}${message(p, 2)}]`
        : zero.test(p[0]) ? `[self assert:(${p[1]}) || ${p[0].match(zero)[1]} equals:${p[0].match(zero)[1]}${message(p, 2)}]`
        : `[self assert:${p[1]} equals:${p[0]}${message(p, 2)}]`,
    XCTAssertEqualObjects: p => `[self assert:${p[1]} equals:${p[0]}${message(p, 2)}]`,
    XCTAssertNotEqual: p => `[self assert:${p[1]} notEqual:${p[0]}${message(p, 2)}]`,
    XCTAssertNotEqualObjects: p => `[self assert:${p[1]} notEqual:${p[0]}${message(p, 2)}]`,
    XCTAssertGreaterThan: p => `[self assertTrue:(${p[0]}) > (${p[1]})${message(p, 2)}]`,
    XCTAssertGreaterThanOrEqual: p => `[self assertTrue:(${p[0]}) >= (${p[1]})${message(p, 2)}]`,
    XCTAssertLessThan: p => `[self assertTrue:(${p[0]}) < (${p[1]})${message(p, 2)}]`,
    XCTAssertLessThanOrEqual: p => `[self assertTrue:(${p[0]}) <= (${p[1]})${message(p, 2)}]`,
    XCTAssertEqualWithAccuracy: p => `[self assertTrue:Math.abs((${p[0]}) - (${p[1]})) <= (${p[2]})${message(p, 3)}]`,
    XCTAssertThrows: p => `[self assertThrows:function() { ${p[0].replace(/^\s*\(\{([\s\S]*)\}\)\s*$/, "$1")}; }]`,
    XCTAssertThrowsSpecificNamed: p => `[self assertThrows:function() { ${p[0]}; }] /* named ${p[2]} */`,
    XCTAssertNoThrow: p => `[self assertNoThrow:function() { ${p[0]}; }]`,
    XCTFail: p => p.length === 1 ? `[self fail:${p[0]}]` : `[self fail]`
};

function translateAssertions(text)
{
    const pattern = /\bXCT[A-Za-z]+(?=\s*\()/g;
    let result = "", last = 0, match;

    while ((match = pattern.exec(text)))
    {
        const make = assertions[match[0]];
        const call = make && macroArguments(text, text.indexOf("(", match.index));

        if (!call)
            continue;

        result += text.slice(last, match.index) + make(call.parts.map(translateAssertions));
        last = pattern.lastIndex = call.end;
    }

    return result + text.slice(last);
}

/* Test support translated already (Tests/VersioningTestModels.j, ...) is imported where the original imports its header. */
const supportDirectory = path.join(__dirname, "..", "Tests"), supportImports = [];
/* --store=<type>: the store the file's tests are run on, in place of the SQLite store. */
const storeOption = (process.argv.find(argument => argument.startsWith("--store=")) || "").slice(8);
/* --xml-store=<type>: a suite FreeCoreData runs on its XML store, on that one. */
const xmlStoreOption = (process.argv.find(argument => argument.startsWith("--xml-store=")) || "").slice(12);
const className = path.basename(process.argv[2], ".m").replace(/Tests$/, "Test").replace(/^NS/, "CP");

/* The platform conditionals: this is the port, never Apple. What "#if !defined(__APPLE__)" keeps
   stays, what "#if defined(__APPLE__)" or "#if !GNUSTEP" keeps goes, with its "#else" the other way. */
source = (function(text)
{
    const out = [], stack = [];

    for (const line of text.split("\n"))
    {
        const directive = line.match(/^\s*#\s*(if|ifdef|ifndef|else|endif)\b\s*(.*)$/);

        if (!directive)
        {
            if (stack.every(frame => frame.keep))
                out.push(line);
            continue;
        }

        const kind = directive[1], condition = directive[2].replace(/\/\*.*$/, "").trim();

        if (kind === "if" || kind === "ifdef" || kind === "ifndef")
        {
            const port = /^!\s*defined\s*\(\s*__APPLE__\s*\)$|^defined\s*\(\s*GNUSTEP\s*\)$|^GNUSTEP$/.test(condition) || (kind === "ifdef" && condition === "GNUSTEP") || (kind === "ifndef" && condition === "__APPLE__");
            const apple = /^__has_include\b/.test(condition) || /^defined\s*\(\s*__APPLE__\s*\)$|^!\s*defined\s*\(\s*GNUSTEP\s*\)$|^!\s*GNUSTEP$/.test(condition) || (kind === "ifdef" && condition === "__APPLE__") || (kind === "ifndef" && condition === "GNUSTEP");

            stack.push({ known: port || apple, keep: !apple });
            if (!(port || apple) && stack.slice(0, -1).every(frame => frame.keep))
                out.push(line);
        }
        else
        {
            const frame = stack[stack.length - 1];

            if (frame && !frame.known)
            {
                if (stack.slice(0, -1).every(outer => outer.keep))
                    out.push(line);
            }
            else if (frame && kind === "else")
                frame.keep = !frame.keep;

            if (kind === "endif")
                stack.pop();
        }
    }

    return out.join("\n");
})(source);

/* The licence is the repository's: the comment that repeats it goes. */
source = source.replace(/\/\*(?:(?!\*\/)[\s\S])*?Permission is hereby granted(?:(?!\*\/)[\s\S])*?\*\/\n?/g, "");

/* An interface says what its implementation's first line and instance
   variables are: a property is an instance variable with accessors. */
const interfaces = {};

source = source.replace(/@interface\s+(\w+)\s*(?::\s*(\w+))?\s*(?:<[^>\n]*>)?\s*(?:\(\s*\w*\s*\))?\s*\n?(?:\{([\s\S]*?)\})?([\s\S]*?)@end\n/g, (all, name, superclass, ivars, body) =>
{
    const entry = interfaces[name] || (interfaces[name] = { superclass: null, ivars: [] });

    if (superclass)
        entry.superclass = superclass;

    (ivars || "").split(";").forEach(declaration =>
    {
        const match = declaration.trim().match(/^([\w\s<>,]+?)[\s\*]+(\w+)$/);

        if (match)
            entry.ivars.push("    " + match[1].trim().replace(/^NS(?=[A-Z][a-z])/, "CP") + " " + match[2] + ";");
    });

    /* a @dynamic property is the managed object's to answer: no variable, no accessors */
    body.replace(/@property\s*(?:\([^)]*\))?\s*([\w\s<>,]+?)[\s\*]+(\w+)\s*;/g, (property, type, propertyName) =>
        dynamicProperties.has(propertyName) ? 0 : synthesizedProperties.add(propertyName) && entry.ivars.push("    " + type.trim().replace(/^NS(?=[A-Z])/, "CP").replace(/^(?:unsigned |long )+\w*$/, "int") + " " + propertyName + " @accessors;"));

    return "";
});

/* What is not Objective-J: imports, ARC and nullability words. */
source = source
    .replace(/^[ \t]*#import "(\w+)\.h"[ \t]*\n/gm, (all, name) =>
        fs.existsSync(path.join(supportDirectory, name + ".j")) ? (supportImports.push(name), "") : "")
    .replace(/^[ \t]*#import .*\n/gm, "")
    .replace(/@implementation\s+(\w+)\b(?!\s*[(:])[ \t]*\n(\s*\{[\s\S]*?\}\n)?/g, (all, name, ownIvars) =>
    {
        const entry = interfaces[name] || { superclass: null, ivars: [] },
            isTest = entry.superclass === "XCTestCase" || /Tests$/.test(name) && !entry.superclass,
            superclass = isTest ? "OJTestCase" : (entry.superclass || "NSObject"),
            ivars = entry.ivars.slice();

        (ownIvars || "").replace(/^\s*\{|\}\s*$/g, "").split(";").forEach(declaration =>
        {
            const match = declaration.trim().match(/^([\w\s<>,]+?)[\s\*]+(\w+)$/);

            if (match)
                ivars.push("    " + match[1].trim().replace(/^NS(?=[A-Z][a-z])/, "CP") + " " + match[2] + ";");
        });

        return "@implementation " + (isTest ? name.replace(/Tests$/, "Test") : name) + " : " + superclass + "\n" +
               (ivars.length ? "{\n" + ivars.join("\n") + "\n}\n" : "");
    })
    .replace(/^[ \t]*@(?:dynamic|synthesize)\s+[^;\n]*;\n?/gm, "")
    .replace(/\b(__block|__weak|__strong|__unsafe_unretained|__autoreleasing|_Nullable|_Nonnull|nullable|nonnull)\s+/g, "");

/* A C function's block parameter is a parameter like another. */
source = source.replace(/([,(]\s*)[A-Za-z_][\w \t\*]*?\(\s*\^\s*(\w+)\s*\)\s*\([^)]*\)(?=\s*[,)])/g, "$1id $2");

/* An out-parameter is a reference: its type is @ref and it is read and
   written through @deref. */
const references = new Set();

source = source.replace(/\(\s*(?:id\s*\*|\w+\s*\*\s*\*)\s*\)\s*(\w+)/g, (all, name) =>
{
    references.add(name);
    return "(@ref)" + name;
});

source.replace(/^(?:static\s+)?(?:[A-Za-z_]\w*[\s\*]+)+[A-Za-z_]\w*\s*\(([^)]*)\)\s*\n?\{/gm, (all, parameters) =>
    parameters.replace(/(?:\bid\s*\*|\*\s*\*)\s*(\w+)/g, (parameter, name) => references.add(name)));

references.forEach(name =>
    source = source.replace(new RegExp("(\\b\\w+[ \\t]*|[)\\]*][ \\t]*)?\\*\\s*" + name + "\\b", "g"), (all, before) =>
        /* "Type *name" declares, "a * name" multiplies; "return *name" reads */
        (before && !/^return\s*$/.test(before)) ? all : (before || "") + "@deref(" + name + ")"));

/* "if (error) *error = …" assigns through the reference too */
references.forEach(name =>
    source = source.replace(new RegExp("\\)([ \\t]*)\\*\\s*" + name + "\\b(?=\\s*=[^=])", "g"), ")$1@deref(" + name + ")"));

/* Objective-J does not join adjacent string literals. */
for (let pass = 0; pass < 8; pass++)
    source = source.replace(/(@"(?:[^"\\\n]|\\.)*)"\s+@?"((?:[^"\\\n]|\\.)*")/g, "$1$2");

source = translateAssertions(source);

source = source
    /* exceptions are JavaScript's, and there is no pool or pragma */
    .replace(/^[ \t]*#\s*pragma\b.*\n/gm, "")
    .replace(/@try\b/g, "try")
    .replace(/@catch\s*\(\s*[\w\s\*]*?(\w+)\s*\)/g, "catch ($1)")
    .replace(/@finally\b/g, "finally")
    .replace(/@throw\b/g, "throw")
    .replace(/@autoreleasepool\s*\{/g, "{")
    /* a C function is a function, its parameters their names; an out-parameter is left to a person */
    .replace(/^(?:static\s+)?(?:inline\s+)?(?:[A-Za-z_]\w*(?:\s*<[^>\n]*>)?[\s\*]+)+([A-Za-z_]\w*)\s*\(([^)]*)\)\s*\n?\{/gm, (all, name, parameters) =>
        "function " + name + "(" + parameters.replace(/\(\s*\^\s*(\w+)\s*\)\s*\([^)]*\)/g, "$1").split(",").map(p => p.trim().split(/[\s\*]+/).pop()).filter(p => p && p !== "void").join(", ") + ")\n{")
    /* fast enumeration is for-of over what the collection enumerates (Tests/CDTestSupport.j) */
    .replace(/\bfor\s*\(\s*(?:[A-Za-z_]\w*(?:\s*<[^>\n]*>)?[\s\*]+)+([A-Za-z_]\w*)\s+in\s+((?:[^()]|\((?:[^()]|\([^()]*\))*\))+)\)/g, "for (var $1 of CDEach($2))")
    .replace(/\bfor\s*\(\s*(?:unsigned\s+)?(?:int|long|NSU?Integer|size_t)\s+(\w+)\s*=/g, "for (var $1 =")
    /* a block variable is a var */
    .replace(/^([ \t]+)[\w\s\*<>]+?\(\s*\^\s*(\w+)\s*\)\s*\([^)]*\)\s*=/gm, "$1var $2 =")
    /* a typed local declaration is a var */
    .replace(/^([ \t]+)(?:const\s+)?(?:id\s*<\w+>|id|BOOL|NSU?Integer|NS\w+(?:Options?|Type|Result|Policy|Rule|Style)|u?int(?:\d+_t)?|long long|long|double|float|CGFloat|NSTimeInterval|SEL|Class|(?:NS|CD|XCT)\w+(?:\s*<[^>\n]*>)?\s*\*+|\w+\s*\*+)\s*(\w+)(\s*(?:=|;|,))/gm,
        "$1var $2$3")
    .replace(/^([ \t]+var [^;\n]*?),\s*\*\s*(?=\w+\s*=)/gm, "$1, ")
    .replace(/^([ \t]+var [^;\n]*?),\s*\*\s*(?=\w+\s*=)/gm, "$1, ")
    /* an out-parameter is a reference */
    .replace(/:\s*&(\w+)/g, ":@ref($1)")
    /* blocks are functions */
    .replace(/\^\s*(?:\w[\w\s\*]*?)?\(([^)]*)\)\s*\{/g, (all, parameters) =>
        "function(" + parameters.split(",").map(p => p.trim().split(/[\s\*]+/).pop()).filter(p => p !== "void").join(", ") + ")\n{")
    // A block that names what it returns: ^BOOL{ ... }
    .replace(/\^\s*(?:BOOL|id|void|NSUInteger|NSInteger|NSString \*|NSArray \*)\s*\{/g, "function() {")
    .replace(/\^\s*\{/g, "function()\n{")
    /* boxed values are the values */
    .replace(/@\(/g, "(")
    .replace(/@(YES|NO)\b/g, "$1")
    .replace(/@(-?\d[\d.]*)[UuLlFf]*\b/g, "$1")
    /* casts to an object type say nothing */
    .replace(/\((?:id|(?:NS|CD)\w+\s*\*)\)\s*(?=[\[\w@])/g, "")
    .replace(/\bNS(?=[A-Z])/g, "CP")
    /* a string is a value: there is no mutable one */
    .replace(/\bCPMutableString\b/g, "CPString");

source = source
    .replace(/\bself\.(\w+)\s*(\+\+|--)\s*;/g, (all, key, operator) => "[self set" + key[0].toUpperCase() + key.slice(1) + ":[self " + key + "] " + operator[0] + " 1];")
    .replace(/\bself\.(\w+)\s*([-+])=\s*([^;\n]+);/g, (all, key, operator, value) => "[self set" + key[0].toUpperCase() + key.slice(1) + ":[self " + key + "] " + operator + " " + value + "];");

/* Objective-J has no dot syntax: "a.b = c" would set a JavaScript property
   and say nothing.  The value runs to the semicolon that ends the
   statement, over as many lines as it takes. */
source = (function(text)
{
    const start = /^([ \t]+)([A-Za-z_][\w.]*?)\.([a-z]\w*)[ \t]*=(?!=)[ \t]*/gm;
    let out = "", last = 0, match;

    while ((match = start.exec(text)) !== null)
    {
        let depth = 0, index = start.lastIndex, inString = false;

        for (; index < text.length; index++)
        {
            const character = text[index];

            if (inString)
            {
                if (character === "\\")
                    index++;
                else if (character === "\"")
                    inString = false;
            }
            else if (character === "\"")
                inString = true;
            else if (character === "[" || character === "(" || character === "{")
                depth++;
            else if (character === "]" || character === ")" || character === "}")
                depth--;
            else if (character === ";" && depth === 0)
                break;
        }

        if (index >= text.length || depth !== 0)
            continue;

        out += text.slice(last, match.index) + match[1] + "[" + readDots(match[2]) + " set" + match[3][0].toUpperCase() + match[3].slice(1) + ":" +
               text.slice(start.lastIndex, index) + "];";
        last = index + 1;
        start.lastIndex = last;
    }

    return out + text.slice(last);
})(source);

/* "a.b.c" read as "[[a b] c]", where it is plain identifiers all the way. */
function readDots(expression)
{
    if (!/^[A-Za-z_]\w*(\.[a-z]\w*)+$/.test(expression))
        return expression;

    return expression.split(".").reduce((target, key) => "[" + target + " " + key + "]");
}

/* The code outside string literals and comments, passed through `change`. */
function outsideStringsAndComments(text, change)
{
    return text.replace(/(@?"(?:[^"\\\n]|\\.)*"|\/\*[\s\S]*?\*\/|\/\/[^\n]*)|((?:(?!@?"|\/\*|\/\/)[\s\S])+)/g,
        (all, literal, code) => literal !== undefined ? literal : change(code));
}

source = outsideStringsAndComments(source, code => code
    /* a scalar cast says nothing, and neither does discarding a value */
    .replace(/\((?:CPU?Integer|u?int(?:\d+_t)?|unsigned(?: long| int)?|long(?: long)?|double|float|BOOL|CGFloat|CPTimeInterval)\)\s*(?=[\w\[(@-])/g, "")
    .replace(/^([ \t]*)\(void\)\s*/gm, "$1")
    .replace(/\bNULL\b/g, "nil")
    .replace(/\bfabs\(/g, "Math.abs(")
    .replace(/\((?:CP|NS)\w*(?:Type|Rule|Options?|Result|Policy|Modifier|Style)\)\s*(?=[\w\[@(])/g, "")
    /* a number has no C suffix */
    .replace(/\b(\d+)(?:[uU][lL]{0,2}|[lL]{1,2}[uU]?)\b/g, "$1")
    .replace(/\b(\d+\.\d+)[fF]\b/g, "$1")
    /* reading "a.b.c" is "[[a b] c]" */
    .replace(/(?<![\w.\]$)])(?!Math\b|console\b|self\.fail)([A-Za-z_]\w*)((?:\.[a-z_]\w*)+)\b(?!\s*[(:])/g, (all, base, keys) =>
        keys.slice(1).split(".").reduce((target, key) => "[" + target + " " + key + "]", base)));

source = outsideStringsAndComments(source, code => code
    /* a cast to a pointer type says nothing */
    .replace(/\(\s*[A-Za-z_]\w*(?:\s*<[^>\n]*>)?\s*\*+\s*\)\s*/g, "")
    /* a constant the file defines for others is a global */
    .replace(/^(?:const\s+)?[A-Za-z_]\w*\s*\*\s*const\s+(\w+)\s*=/gm, "$1 =")
    /* a file's static variable is a var */
    .replace(/^static\s+(?:const\s+)?[\w\s<>]+?[\s\*]+(?:const\s+)?(\w+)\s*(=|;)/gm, "var $1$2")
    /* "function" is JavaScript's word */
    .replace(/\bfunction\b(?!\s*\(|\s+\w+\s*\()/g, "aFunction")
    /* the stores the port has are named in a list of store types */
    .replace(/,\s*CP(?:SQLite|XML)StoreType\b(?!"\s*:)/g, all => storeOption && /SQLite/.test(all) ? all : "")
    .replace(/(?<!:\s*)\bCP(?:SQLite|XML)StoreType\s*,\s*/g, all => storeOption && /SQLite/.test(all) ? all : "")
    .replace(/\bCPSQLiteStoreType\b/g, storeOption || "CPSQLiteStoreType")
    .replace(/\bCPXMLStoreType\b/g, xmlStoreOption || "CPXMLStoreType"));

/* a property's variable has the property's name, and a number is %d */
synthesizedProperties.forEach(name =>
    source = source.replace(new RegExp("(?<![\\w.\"])_" + name + "\\b", "g"), name));
source = source.replace(/%(?:l{1,2}|z|h{1,2})([udi])/g, "%d");

/* Cappuccino names a function by its selector, as Apple does: gnustep-base takes it without the colon */
source = source.replace(/(expressionForFunction:\s*@"[A-Za-z]+)"/g, "$1:\"");

/* a subscript with a string, assigned to, is setObject:forKey: */
source = source.replace(/^([ \t]+)(\w+)\[(@"(?:[^"\\]|\\.)*"|\b(?:key|name|\w+Key|\w+Name)\b)\]\s*=(?!=)\s*([^;\n]+);/gm, "$1[$2 setObject:$4 forKey:$3];");

/* a subscript with a string is objectForKey:, the string being a literal */
for (let pass = 0; pass < 4; pass++)
    source = source.replace(/(\[(?:[^\[\]"]|\[[^\[\]"]*\])*\]|\b[A-Za-z_]\w*)\[(@"(?:[^"\\]|\\.)*"|\b(?:key|name|\w+Key|\w+Name)\b)\]/g, "[$1 objectForKey:$2]");

/* +dictionaryWithObjectsAndKeys: takes no nil at its end in Cappuccino. */
(function()
{
    const marker = /(?:dictionary|init)WithObjectsAndKeys:/g;
    let found;

    while ((found = marker.exec(source)))
    {
        let depth = 0, index = found.index + found[0].length;

        for (; index < source.length; index++)
        {
            const character = source[index];

            if (character === "[" || character === "(" || character === "{")
                depth++;
            else if (character === "]" || character === ")" || character === "}")
            {
                if (depth === 0)
                    break;
                depth--;
            }
        }

        const before = source.slice(0, index).replace(/,\s*nil\s*$/, "");

        source = before + source.slice(index);
    }
})();

/* A test that needs a store kept in a file (SQLite, XML) waits for one:
   its name no longer starts with "test", so it is not run.  So does a
   test that sends itself a message whose method needs one. */
(function()
{
    const needsFile = /\bCP(?:SQLite|XML)StoreType\b|\bsqlite3_/,
        helpers = [];

    source.replace(/^(?:[-+]\s*(?:\([^)]*\)\s*)?|function\s+)(\w+)([\s\S]*?\n\}\n)/gm, (all, name, rest) =>
    {
        if (!/^test/.test(name) && needsFile.test(rest))
            helpers.push(name);
    });

    const sendsHelper = helpers.length ? new RegExp("(?:\\[self\\s+|\\b)(?:" + helpers.join("|") + ")\\b") : null;

    source = source.replace(/^-\s*\(void\)\s*(test\w*)([\s\S]*?\n\}\n)/gm, (all, name, rest) =>
        needsFile.test(rest) || (sendsHelper && sendsHelper.test(rest)) ? "- (void)fileStore_" + name + rest : all);
})();

/* What a person has to finish. */
const unfinished = [
    [/\bfor\s*\([^;)]*\sin\s/, "fast enumeration"],
    [/^\s*#\s*(if|ifdef|ifndef|else|elif|endif|define|pragma)\b/, "preprocessor"],
    [/@interface\b|@property\b|@dynamic\b|@synthesize\b/, "declaration"],
    [/@synchronized/, "Objective-C statement"],
    [/\]\.[a-z_]\w*/, "dot syntax"],
    [/\bdispatch_\w+|\bXCTestExpectation\b|waitForExpectations/, "concurrency"],
    [/\b(sqlite3_\w+|malloc|free|memcpy|sizeof)\s*\(/, "C"],
    [/^(?:[^"\/]|"(?:[^"\\]|\\.)*")*?\b(?!Math\.|self\.fail)[a-z_]\w*\.[a-z]\w*\b(?!\s*\()/, "dot syntax"],
    [/^static\s/, "C"]
];

source = source.split("\n").map(line =>
{
    const found = unfinished.find(entry => entry[0].test(line));

    return found ? line.match(/^\s*/)[0] + "// TRANSLATE: " + found[1] + "\n" + line : line;
}).join("\n");

process.stdout.write(
    "@import <Foundation/Foundation.j>\n" +
    "@import <OJUnit/OJTestCase.j>\n\n" +
    "@import \"../CoreData/CoreData.j\"\n" +
    "@import \"CDTestSupport.j\"\n" +
    supportImports.filter(name => name + ".j" !== path.basename(process.argv[2], ".m") + ".j").map(name => "@import \"" + name + ".j\"\n").join("") + "\n" +
    "// Translated from FreeCoreData's Tests/" + path.basename(process.argv[2]) + " (" + className + ").\n" +
    source.replace(/^\n+/, "\n"));
