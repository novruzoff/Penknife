# Third-party notices

Penknife has no third-party package dependencies. It includes or derives
from the following third-party material. Penknife's own code is covered by
[LICENSE](LICENSE); the terms below apply only to the material named.

## EFF Large Wordlist

- Used by: Password Generator, for passphrases.
- File: `Packages/PenknifeKit/Sources/Tools/PasswordGenerator/Resources/eff_large_wordlist.txt`
- Source: https://www.eff.org/files/2016/07/18/eff_large_wordlist.txt
  (Electronic Frontier Foundation, https://www.eff.org/dice)
- License: Creative Commons Attribution 3.0 Unported (CC BY 3.0),
  https://creativecommons.org/licenses/by/3.0/
- Changes: the dice numbers were removed, leaving one word per line in the
  original order. No words were added, removed or changed. Details and
  the SHA-256 of the original file are in
  [WORDLIST_SOURCE.md](Packages/PenknifeKit/Sources/Tools/PasswordGenerator/Resources/WORDLIST_SOURCE.md).
- The app credits it under Settings > Acknowledgments.

## OKLab

- Used by: Color Picker (`ColorConversion.oklab(_:)` and
  `ColorConversion.color(_:in:alpha:)` for OKLab, in
  `Packages/PenknifeKit/Sources/Tools/ColorTools/ColorConversion.swift`).
- Source: Björn Ottosson, "A perceptual color space for image processing"
  (2020), https://bottosson.github.io/posts/oklab/
- The conversion follows the reference functions in that post, with its
  published matrices. The author places that code in the public domain, and
  also offers it under the MIT license. No notice is required; it is
  credited here and in the app.

## CSS Color Module Level 4 (W3C)

- Used by: Color Picker, in
  `Packages/PenknifeKit/Sources/Tools/ColorTools/ColorConversion.swift` and
  `Packages/PenknifeKit/Sources/Tools/ColorTools/ColorAnalysis.swift`.
- Source: CSS Color Module Level 4, https://www.w3.org/TR/css-color-4/
- What is used:
  - Ported code: the HSL to sRGB conversion
    (`ColorConversion.color(_:alpha:)` for `HSL`) is a Swift port of the
    spec's sample function `hslToRgb` ("Converting HSL Colors to sRGB").
  - Derived code: the gamut mapping in `GamutMapping.nearestSRGB(_:)`
    implements the spec's "Binary Search Gamut Mapping with Local MINDE"
    algorithm, step by step, with the spec's constants (JND 0.02, epsilon
    0.0001).
  - Constants: the sRGB and Display P3 to XYZ matrices, in the exact
    rational form the spec's color conversion sample code gives.
- Each of these places carries a source comment pointing here. The material
  is used under the W3C Software and Document License, reproduced below.

> This software includes material copied from or derived from CSS Color
> Module Level 4, https://www.w3.org/TR/css-color-4/.
> Copyright © 2026 World Wide Web Consortium.
> https://www.w3.org/copyright/software-license-2023/

### W3C Software and Document License (2023 version)

This work is being provided by the copyright holders under the following
license.

**License**

By obtaining and/or copying this work, you (the licensee) agree that you
have read, understood, and will comply with the following terms and
conditions.

Permission to copy, modify, and distribute this work, with or without
modification, for any purpose and without fee or royalty is hereby granted,
provided that you include the following on ALL copies of the work or
portions thereof, including modifications:

- The full text of this NOTICE in a location viewable to users of the
  redistributed or derivative work.
- Any pre-existing intellectual property disclaimers, notices, or terms and
  conditions. If none exist, the W3C software and document short notice
  should be included.
- Notice of any changes or modifications, through a copyright statement on
  the new code or document such as "This software or document includes
  material copied from or derived from [title and URI of the W3C document].
  Copyright © [$year-of-document] World Wide Web Consortium.
  https://www.w3.org/copyright/software-license-2023/"

**Disclaimers**

THIS WORK IS PROVIDED "AS IS," AND COPYRIGHT HOLDERS MAKE NO
REPRESENTATIONS OR WARRANTIES, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED
TO, WARRANTIES OF MERCHANTABILITY OR FITNESS FOR ANY PARTICULAR PURPOSE OR
THAT THE USE OF THE SOFTWARE OR DOCUMENT WILL NOT INFRINGE ANY THIRD PARTY
PATENTS, COPYRIGHTS, TRADEMARKS OR OTHER RIGHTS.

COPYRIGHT HOLDERS WILL NOT BE LIABLE FOR ANY DIRECT, INDIRECT, SPECIAL OR
CONSEQUENTIAL DAMAGES ARISING OUT OF ANY USE OF THE SOFTWARE OR DOCUMENT.

The name and trademarks of copyright holders may NOT be used in advertising
or publicity pertaining to the work without specific, written prior
permission. Title to copyright in this work will at all times remain with
copyright holders.

## Other references

The sRGB transfer curve (IEC 61966-2-1), the HSB formulas and the WCAG 2.x
contrast and luminance definitions are published formulas, implemented
from their definitions. No code was copied, so no notice applies.
