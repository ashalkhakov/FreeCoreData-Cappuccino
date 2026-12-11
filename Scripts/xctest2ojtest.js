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

/* What is not Objective-J: imports, the test class's interface, ARC and nullability words. */
source = source
    .replace(/^[ \t]*#import .*\n/gm, "")
    .replace(/@interface\s+\w+\s*:\s*XCTestCase\s*\n(?:\{([\s\S]*?)\}\s*)?@end\n/g,
        (all, ivars) => ivars ? "// TRANSLATE: instance variables of the test class\n/*{" + ivars + "}*/\n" : "")
    .replace(/@implementation\s+(\w+?)Tests\b(?!\s*\()/g, "@implementation $1Test : OJTestCase")
    .replace(/\b(__block|__weak|__strong|__unsafe_unretained|__autoreleasing|_Nullable|_Nonnull|nullable|nonnull)\s+/g, "");

source = translateAssertions(source);

source = source
    /* a typed local declaration is a var */
    .replace(/^([ \t]+)(?:const\s+)?(?:id\s*<\w+>|id|BOOL|NSU?Integer|u?int(?:\d+_t)?|long long|long|double|float|CGFloat|NSTimeInterval|SEL|Class|(?:NS|CD|XCT)\w+(?:\s*<[^>\n]*>)?\s*\*+|\w+\s*\*+)\s*(\w+)(\s*(?:=|;|,))/gm,
        "$1var $2$3")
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

/* What a person has to finish. */
const unfinished = [
    [/\bfor\s*\([^;)]*\bin\b/, "fast enumeration"],
    [/^\s*#\s*(if|ifdef|ifndef|else|elif|endif|define|pragma)\b/, "preprocessor"],
    [/@try|@catch|@finally|@throw|@autoreleasepool|@synchronized/, "Objective-C statement"],
    [/\bdispatch_\w+|\bXCTestExpectation\b|waitForExpectations/, "concurrency"],
    [/\b(sqlite3_\w+|malloc|free|memcpy|sizeof)\s*\(/, "C"],
    [/^(?:[^"\/]|"(?:[^"\\]|\\.)*")*?\b(?!Math\.|self\.fail)[a-z_]\w*\.[a-z]\w*\b(?!\s*\()/, "dot syntax"],
    [/^static\s|^\w[\w\s\*]*\s\*?\w+\s*\([^)]*\)\s*$/, "C function"]
];

source = source.split("\n").map(line =>
{
    const found = unfinished.find(entry => entry[0].test(line));

    return found ? line.match(/^\s*/)[0] + "// TRANSLATE: " + found[1] + "\n" + line : line;
}).join("\n");

process.stdout.write(
    "@import <Foundation/Foundation.j>\n" +
    "@import <OJUnit/OJTestCase.j>\n\n" +
    "@import \"../CoreData/CoreData.j\"\n\n" +
    "// Translated from FreeCoreData's Tests/" + path.basename(process.argv[2]) + " (" + className + ").\n" +
    source.replace(/^\n+/, "\n"));
