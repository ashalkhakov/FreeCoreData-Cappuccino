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

let source = fs.readFileSync(process.argv[2], "utf8");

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

const assertions = {
    XCTAssertTrue: p => `[self assertTrue:${p[0]}${message(p, 1)}]`,
    XCTAssert: p => `[self assertTrue:${p[0]}${message(p, 1)}]`,
    XCTAssertFalse: p => `[self assertFalse:${p[0]}${message(p, 1)}]`,
    XCTAssertNil: p => `[self assertNull:${p[0]}${message(p, 1)}]`,
    XCTAssertNotNil: p => `[self assertNotNull:${p[0]}${message(p, 1)}]`,
    XCTAssertEqual: p => `[self assert:${p[1]} equals:${p[0]}${message(p, 2)}]`,
    XCTAssertEqualObjects: p => `[self assert:${p[1]} equals:${p[0]}${message(p, 2)}]`,
    XCTAssertNotEqual: p => `[self assert:${p[1]} notEqual:${p[0]}${message(p, 2)}]`,
    XCTAssertNotEqualObjects: p => `[self assert:${p[1]} notEqual:${p[0]}${message(p, 2)}]`,
    XCTAssertGreaterThan: p => `[self assertTrue:(${p[0]}) > (${p[1]})${message(p, 2)}]`,
    XCTAssertGreaterThanOrEqual: p => `[self assertTrue:(${p[0]}) >= (${p[1]})${message(p, 2)}]`,
    XCTAssertLessThan: p => `[self assertTrue:(${p[0]}) < (${p[1]})${message(p, 2)}]`,
    XCTAssertLessThanOrEqual: p => `[self assertTrue:(${p[0]}) <= (${p[1]})${message(p, 2)}]`,
    XCTAssertEqualWithAccuracy: p => `[self assertTrue:Math.abs((${p[0]}) - (${p[1]})) <= (${p[2]})${message(p, 3)}]`,
    XCTAssertThrows: p => `[self assertThrows:function() { ${p[0]}; }]`,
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
            const apple = /^defined\s*\(\s*__APPLE__\s*\)$|^!\s*defined\s*\(\s*GNUSTEP\s*\)$|^!\s*GNUSTEP$/.test(condition) || (kind === "ifdef" && condition === "__APPLE__") || (kind === "ifndef" && condition === "GNUSTEP");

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

/* What is not Objective-J: imports, the test class's interface, ARC and nullability words. */
source = source
    .replace(/^[ \t]*#import .*\n/gm, "")
    .replace(/@interface\s+\w+\s*:\s*XCTestCase\s*\n(?:\{([\s\S]*?)\}\s*)?@end\n/g,
        (all, ivars) => ivars ? "// TRANSLATE: instance variables of the test class\n/*{" + ivars + "}*/\n" : "")
    .replace(/@implementation\s+(\w+?)Tests\b(?!\s*\()/g, "@implementation $1Test : OJTestCase")
    .replace(/\b(__block|__weak|__strong|__unsafe_unretained|__autoreleasing|_Nullable|_Nonnull|nullable|nonnull)\s+/g, "");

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
        (/\*\s*\*/.test(parameters) ? "// TRANSLATE: out-parameter\n" : "") +
        "function " + name + "(" + parameters.split(",").map(p => p.trim().split(/[\s\*]+/).pop()).filter(p => p && p !== "void").join(", ") + ")\n{")
    /* fast enumeration is for-of over what the collection enumerates (Tests/CDTestSupport.j) */
    .replace(/\bfor\s*\(\s*(?:[A-Za-z_]\w*(?:\s*<[^>\n]*>)?[\s\*]+)+([A-Za-z_]\w*)\s+in\s+((?:[^()]|\((?:[^()]|\([^()]*\))*\))+)\)/g, "for (var $1 of CDEach($2))")
    .replace(/\bfor\s*\(\s*(?:unsigned\s+)?(?:int|long|NSU?Integer|size_t)\s+(\w+)\s*=/g, "for (var $1 =")
    /* a block variable is a var */
    .replace(/^([ \t]+)[\w\s\*<>]+?\(\s*\^\s*(\w+)\s*\)\s*\([^)]*\)\s*=/gm, "$1var $2 =")
    /* a typed local declaration is a var */
    .replace(/^([ \t]+)(?:const\s+)?(?:id\s*<\w+>|id|BOOL|NSU?Integer|u?int(?:\d+_t)?|long long|long|double|float|CGFloat|NSTimeInterval|SEL|Class|(?:NS|CD|XCT)\w+(?:\s*<[^>\n]*>)?\s*\*+|\w+\s*\*+)\s*(\w+)(\s*(?:=|;|,))/gm,
        "$1var $2$3")
    .replace(/^([ \t]+var [^;\n]*?),\s*\*\s*(?=\w+\s*=)/gm, "$1, ")
    .replace(/^([ \t]+var [^;\n]*?),\s*\*\s*(?=\w+\s*=)/gm, "$1, ")
    /* an out-parameter is a reference */
    .replace(/:\s*&(\w+)/g, ":@ref($1)")
    /* blocks are functions */
    .replace(/\^\s*(?:\w[\w\s\*]*?)?\(([^)]*)\)\s*\{/g, (all, parameters) =>
        "function(" + parameters.split(",").map(p => p.trim().split(/[\s\*]+/).pop()).filter(p => p !== "void").join(", ") + ")\n{")
    .replace(/\^\s*\{/g, "function()\n{")
    /* boxed values are the values */
    .replace(/@\(/g, "(")
    .replace(/@(YES|NO)\b/g, "$1")
    .replace(/@(-?\d[\d.]*)[UuLlFf]*\b/g, "$1")
    /* casts to an object type say nothing */
    .replace(/\((?:id|(?:NS|CD)\w+\s*\*)\)\s*(?=[\[\w@])/g, "")
    .replace(/\bNS(?=[A-Z][a-z]|U?Integer\b)/g, "CP")
    /* Objective-J has no dot syntax: "a.b = c" would set a JavaScript property and say nothing */
    .replace(/^([ \t]+)([\w.\[\] :@"]+?)\.([a-z]\w*)\s*=(?!=)\s*([^;\n]+);[ \t]*$/gm, (all, indent, target, key, value) =>
        indent + "[" + readDots(target) + " set" + key[0].toUpperCase() + key.slice(1) + ":" + value + "];");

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
    .replace(/\((?:CP|NS)\w*(?:Type|Rule|Options?|Result|Policy|Modifier|Style)\)\s*(?=[\w\[@(])/g, "")
    /* a number has no C suffix */
    .replace(/\b(\d+)(?:[uU][lL]{0,2}|[lL]{1,2}[uU]?)\b/g, "$1")
    .replace(/\b(\d+\.\d+)[fF]\b/g, "$1")
    /* reading "a.b.c" is "[[a b] c]" */
    .replace(/(?<![\w.\]$)])(?!Math\b|console\b|self\.fail)([A-Za-z_]\w*)((?:\.[a-z_]\w*)+)\b(?!\s*[(:])/g, (all, base, keys) =>
        keys.slice(1).split(".").reduce((target, key) => "[" + target + " " + key + "]", base)));

/* a subscript with a string is objectForKey:, the string being a literal */
for (let pass = 0; pass < 4; pass++)
    source = source.replace(/(\[(?:[^\[\]"]|\[[^\[\]"]*\])*\]|\b[A-Za-z_]\w*)\[(@"(?:[^"\\]|\\.)*")\]/g, "[$1 objectForKey:$2]");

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
    "@import \"CDTestSupport.j\"\n\n" +
    "// Translated from FreeCoreData's Tests/" + path.basename(process.argv[2]) + " (" + className + ").\n" +
    source.replace(/^\n+/, "\n"));
