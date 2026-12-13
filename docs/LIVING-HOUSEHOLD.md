# Probably Groceries — The Living Household
## Evidence-Grounded Predictive Intelligence

**מסמך אפיון מחייב לסוכן מימוש | 13 בדצמבר 2026**  
**Repository:** `Chaimalov/probably-groceries` · `main`  
**Scope:** שיפור מנגנון החיזוי וההמלצות בלבד, מקצה לקצה.  
**Product principle:** Invisible Intelligence. Effortless Groceries.

---

## 1. מטרת המשימה

לגרום לרשימת הקניות הקיימת להתמלא מעצמה במוצרים שבאמת סביר שהמשפחה תצטרך, בזמן הנכון ובכמות המתאימה, על סמך מידע שכבר נוצר באופן טבעי באפליקציית הקניות. המערכת תלמד ותשתפר לאורך זמן בלי להטיל על בני הבית עבודת תחזוקה נוספת.

המערכת אינה מנוע שמטרתו להגדיל את סל הקניות. היא נועדה להקטין עומס מחשבתי ולמנוע רכישות מיותרות. המלצה שגויה עולה בתשומת לב, באמון ולעיתים בכסף ובבזבוז מזון. לכן יש להעדיף מעט המלצות מועילות על פני רשימה מלאה בניחושים. היעד ארוך הטווח הוא כיסוי גבוה **באותה רמת דיוק גבוהה**, ולא הגדלת מספר ההמלצות כשלעצמה.

### גבולות המוצר — P01–P05

- **P01 — Zero UX change:** אין מסכים, כפתורים, מצבים, אפשרויות בתפריט, הודעות, תצוגות מלאי או שאלונים חדשים. אין לשנות עיצוב, טיפוגרפיה, ניווט, פעולות מחווה או התנהגות גלילה. נאמנות ל־Apple Reminders ולשפת The Living List הקיימת. אין להחזיר את ״קנייה חדשה״. אין שינוי בממשק השעון, הווידג'טים או Siri.
- **P02 — Grocery-only evidence:** מקורות אישיים הם אך ורק מידע שכבר נאסף או ניתן ללכוד באופן פסיבי מפעולות קיימות באפליקציית הקניות ובמשטחים שלה. מותר להשתמש בשעון המערכת, לוח שנה ציבורי ומידע כללי של המודל. אין לגשת ליומן האישי, למיקום, לקבלות, למצלמה, למתבשלים או למקורות מידע חיצוניים אישיים. אין לפתח אינטגרציות חדשות.
- **P03 — Human ownership:** פריט שהמשתמש הוסיף או אימץ הוא בבעלותו. מערכת החיזוי אינה משנה, מוחקת, מסמנת כנרכש, מזיזה או מעדכנת את כמותו. המלצות מופיעות ומוסרות אך ורק באמצעות המנגנון הקיים ובהבחנה החזותית הקיימת. אין רכישה אוטומטית.
- **P04 — Decision-first:** ה־Decision Model הוא הסמכות להחלטה הסמנטית הסופית אילו מוצרים להמליץ ובאיזו כמות מתוך אפשרויות חוקיות; הקוד מחשב ראיות, מספק הקשר, מנהל תזמון ומחיל אינווריאנטים. אין להחזיר מנוע כללים סמנטיים או fallback סטטיסטי שמוסיף המלצות למשתמש ללא החלטת מודל. מודלים סטטיסטיים לחישוב ראיות ולהשוואה בניסוי מותרים ורצויים.
- **P05 — Safe incremental delivery:** לשמר את הסנכרון, זהויות המוצרים, היסטוריית הרכישות, הרשימות, ההגדרות וספקי המודל הקיימים. אין להקים שרת, מודל יסוד מאומן או SDK משותף לאפליקציות אחרות. אין שינוי בתנאי הסכמה או בהעברת מידע ללא אישור מתאים.

## 2. מצב קיים וחובת בירור — A01–A03

התיעוד שנבדק ב־main (`docs/DECISION-PROVIDERS.md`, `docs/PREDICTION.md`, `docs/ARCHITECTURE.md`) מתאר אירועי רכישה, היסטוריה תחומה, בחירה מתוך קטלוג, זיהוי זהויות, ספקי החלטות, cache, CloudKit, debounce וסינון כפילויות. חלקו היסטורי ועשוי לא לשקף את המימוש העדכני לאחר The Living List (#51). אין להסיק ממנו לבדו שמנגנון חסר בקוד או שפועל בפועל.

- **A01:** להתחיל מ־main העדכני, לתעד commit SHA ולסקור את קוד המימוש בפועל, מבחנים, סכמות, מיגרציות, הגדרות, תהליכי sync, Watch, widgets, Siri, ספקים, CI והפצה. לקרוא AGENTS.md ולברר סתירות בין הוראות היסטוריות למסמך זה. לא להחזיר התנהגות ישנה עקב מסמך מיושן.
- **A02:** למפות את מסלול ההמלצה מקצה לקצה, כולל פעולות מחיקה, אימוץ, סימון רכישה, undo, שינוי כמות, תזמון רקע ושיתוף. למפות מקורות מידע שכבר קיימים, איכותם, retention והאם ניתן לשחזר מצב היסטורי ללא מידע עתידי. לנתח תוצאות אבחון זמינות בלבד; אין להמציא נתונים אמיתיים או להניח גישה למכשיר/קרדיטים.
- **A03:** ליצור `docs/LIVING-HOUSEHOLD.md` (מסמך זה או גרסה שמורה שלו), מטריצת עקיבות לכל מזהי הדרישות, baseline report ותכנית מימוש. להעדיף הרחבה ממוקדת של המימוש הקיים על פני שכבות כפולות או שכתוב רחב. לעדכן תיעוד ישן שסותר את הקוד לאחר המימוש.

## 3. ארכיטקטורת היעד

```mermaid
flowchart TD
  E[Observed grocery events] --> I[Canonical identity projection]
  I --> F[Deterministic evidence engine]
  F --> M[Versioned household memory]
  I --> C[Decision context builder]
  F --> C
  M --> C
  C --> D[Configured decision provider]
  D --> V[Validation and action guardrails]
  V --> L[Existing Living List projection]
  L --> E
  E --> B[Offline replay and evaluation]
  D --> B
  V --> B
  S[Refresh coordinator] --> C
```

אלה גבולות אחריות לוגיים, לא הוראה ליצור שבעה שירותים, מחלקות או מסדי נתונים חדשים. לשמר את האחסון המקומי ואת מודל CloudKit הקיים ככל שניתן. ניתן לממש את רוב החישובים כפונקציות טהורות עם clock מוזרק ו־typed data contracts. אין לבצע חישוב כבד או רשת ב־render loop או על נתיב ההקלדה.

## 4. Observations & Identity — D01–D05

- **D01 — Observed events:** לתעד או לשמר אירועי רכישה מאומתים לפי סמנטיקת האפליקציה (check-off הוא אות לרכישה, לא קבלה ולא צריכה מוכחת), הוספה ידנית, שינוי כמות/יחידה, הצגת המלצה בפועל ככל שניתן לזהות ללא tracking חדש פולשני, אימוץ, הסרה, expiration, undo ותיקון. לשמר מקור פעולה: manual / recommendation / watch / widget / Siri / sync / system בהתאם לקיים; להפריד provenance של המלצה ממכשיר מקור. תאריך התרחשות ותאריך קליטה/זמינות, מזהה אירוע יציב, scope, version ומזהי פריט/מוצר נחוצים. אין ליצור אירוע רכישה כתוצאה מהצעה או הוספה בלבד.
- **D02 — Idempotency and corrections:** מניעת כפילויות, replay יציב, תיקונים הפיכים ו־tombstones לפי מנגנון הקיים. אירועים סינתטיים/מיגרציה יסומנו; אין להמציא היסטוריית חשיפות, מחיקות או הוספות שלא נשמרו בעבר. הבחנה בין unknown לבין false. הימנעות מאיסוף תוכן הערות, תמונות או מזהי חשבון לניתוח.
- **D03 — Identity:** להשתמש בזהות הקנונית ובקשרי alias המאומתים שכבר קיימים. להתאים ראיות לפי identity version ולהשתמש באותה זהות לאורך context, suppression, feedback, quantities והערכה. אין למזג על סמך דמיון מחרוזת בלבד; פלפל אדום ופלפל ירוק, חלב רגיל ונטול לקטוז, או מוצרים בעלי יחידה לא תואמת עשויים להיות נפרדים. אם נדרש שינוי סמנטי בזהות, להשתמש בתהליך הקיים של Decision Model עם ראיות ויכולת תיקון; אין לבצע re-identification גורף כחלק ממשימת החיזוי.
- **D04 — Units:** נרמול יחידות רק בהמרות ודאיות ומותרות. לא להמיר אריזות לליטרים/גרמים ללא גודל אריזה ידוע, לא להניח שיחידה לא מוגדרת שווה ל־1. לא למחוק את הערך המקורי. השוואת כמויות רק בין יחידות תואמות.
- **D05 — Scope:** ראיות של קנייה ונתיב קנייה משויכות לרשימה/חנות; למנוע כפילות בין רשימות המשתייכות לאותו משק בית רק אם קיימת סמנטיקה והרשאה מפורשות. לא לערבב רשימות אישיות או משקי בית נפרדים. אין לייצר חוסר התאמה בין מכשירים בעקבות aliases או אירועים שהגיעו באיחור.

## 5. Evidence Engine — E01–E06

מטרת המנוע היא להפוך היסטוריה לראיות קומפקטיות, ניתנות לשחזור ומבוססות נתונים. הוא אינו מחליט האם להכניס המלצה לרשימה.

- **E01 — Frequency & recency:** לכל זהות לחשב מספר רכישות/סלי קנייה נפרדים, first/last seen, גיל הרכישה האחרונה, תדירות על פני חלונות זמן, תדירות עם דעיכת זמן, מרווחי רכישה טיפוסיים (median, MAD או quantiles), מגמת שינוי ותמיכה סטטיסטית. להבחין בין כמה יחידות באותו סל לכמה מחזורי רכישה; לבדוק grouping קיים של trips ולא לשנות את route learning. לכל metric לציין יחידה, גודל מדגם וחלון.
- **E02 — Quantity:** לחשב חציון/התפלגות של כמויות תואמות, כמות אחרונה, מרווח אחרי רכישה בכמות גבוהה/נמוכה וקשר אפשרי בין כמות למרווח. לא להניח יחס ליניארי של כמות ומשך צריכה. כשאין תמיכה מספקת, להחזיר unknown ולהעביר למודל חלופות בטוחות מההיסטוריה ומהברירות המותרות. רכישה גדולה, רכישה כפולה ואי־התאמת יחידות הן מקרי בדיקה מחייבים.
- **E03 — Temporal/seasonal:** יום בשבוע ושבת/חגים לפי לוח שנה רלוונטי ואזור זמן מקומי של משק הבית ככל שניתן להסיק מהגדרות קיימות, בלי גישה למיקום. ללמוד דפוסים רק כשיש ראיות חוזרות; היסטוריה של חג אחד אינה הוכחת מחזור שנתי. להפריד UTC לצורכי אחסון מיום מקומי לצורכי חיזוי; לבדוק DST ומעבר יום.
- **E04 — Associations:** קשרים בין מוצרים מסלי קניות קיימים ומהרשימה הפעילה, כגון co-occurrence, conditional frequency ותמיכה. להתחשב בשכיחות בסיסית כדי למנוע קשרים מלאכותיים בין מוצרים נפוצים. קשר אינו הוכחת מתכון או צורך. אין להוסיף מוצרים חדשים לקטלוג על סמך ידע כללי בלבד. מותר למודל לבחור מוצר קיים שנרכש מעט אם ההקשר מצדיק.
- **E05 — Feedback evidence:** לשקף הסרות, זמני דחייה, רכישות אחרי דחייה, שינויי כמות והוספות ידניות. להבחין בין החלטת מודל, שיבוץ ברשימה, חשיפה ככל שידועה, אימוץ ורכישה. לא לסווג אי־פעולה כשלילי בלי מידע על חשיפה והזדמנות רכישה. המערכת תעדכן עובדות גם כשהספק לא זמין.
- **E06 — Feature contracts:** כל הראיות הן as-of timestamp, תלויות גרסה וניתנות לשחזור. להכין typed `ProductEvidence` ו־`ListContext` או להרחיב ישויות מקבילות. לשלוח סיכום + דגימה קטנה של אירועים תומכים, לא לשכפל את כל ההיסטוריה בכל שאלה. אין לאבד מועמד רק בגלל cap שרירותי או בגלל שחסרים לו 3 רכישות; לדווח coverage ו־unknown. ניתן לתחום payload ולהשתמש באצוות שמכסות את כל המועמדים הזכאים במסגרת מחזור החלטה מוגדר.

### 5.1 חיזוי זמן לרכישה חוזרת — T01–T03

- **T01:** להפיק אומדן זמן לרכישה הבאה, ובמידת האפשר הסתברות לרכישה מתועדת בחלונות 3 ו־7 ימים. לבחון תחילה baseline robust של מרווחים/תדירות מול מודל renewal/time-to-event פשוט עם pooling/shrinkage לפי קבוצות תקפות מקומיות. אין לאמן רשת נוירונים על משק בית יחיד.
- **T02:** אם מותאם survival model, להגדיר `T` כזמן בין אירועי רכישה נפרדים, `S(t)` כהסתברות שלא נרשמה רכישה עד גיל t. הסתברות מותנית בחלון h: `1 - S(t+h)/S(t)` כאשר המכנה חיובי ותחום האומדן נתמך. להתחשב ב־right censoring של המרווח הנוכחי, בתלות בין אירועים, בשינויי הרגלים ובתצפית חלקית. מותר לבחון empirical survival, Weibull או discrete hazard; לבחור באמצעות validation ולא לפי יוקרה. אין extrapolation חסרת בסיס, ואין להניח שהתפלגות אחת מתאימה לכל המוצרים. המודל חייב להחזיר unknown/low support כאשר לא ניתן לאמוד באופן אמין.
- **T03:** הסתברות לרכישה מתועדת אינה הסתברות לכך שהמוצר חסר בבית. אין להציג אותה למשתמש ואין להתייחס לציון/ביטחון של ספק ההחלטות כהסתברות מכוילת. כשאין מספיק נתונים לכיול, להשתמש בראיות תיאוריות בלבד. לשמור גרסת estimator, horizon, תמיכה ומצב calibration. יעד חלונות 3/7 ימים הוא ברירת ניסוי, לא עובדה מחקרית.

## 6. Household Memory — M01–M04

לשמור זיכרון פנימי מובנה, לא טקסט חופשי מצטבר ולא מקור עובדות חלופי. הפרופיל יכול להיות cache נגזר של מידע קיים או ישות נפרדת רק אם נדרש. להעדיף regeneration פשוט על מנגנון כבד.

| סוג זיכרון | תוכן |
|---|---|
| Identity | זהות קנונית וקישורי aliases מאומתים |
| Replenishment | תדירות, מרווחים וראיות לחידוש רכישה |
| Quantity | התפלגות כמויות תואמות והקשר למרווחים |
| Routine | מחזוריות שבועית/עונתית ותמיכת תצפיות |
| Associations | קשרים בין זהויות והקשר רשימה |
| Feedback | משוב, דחיות והצלחה בתזמון |
| Estimated availability | הערכה איכותית: likely sufficient / possibly low / unknown, רק עם תמיכה |

- **M01:** להפריד `observed facts`, `derived evidence`, `inferred hypotheses`. לכל מסקנה: scope, product ID, evidence refs או digest, asOf, support, provenance, version, uncertainty/unknown, expiry/invalidation. אין להסיק מלאי מוחלט, כמות צריכה או מועד תפוגה מדויק מרכישות בלבד.
- **M02:** זיכרון אינו מקור ראיה לעצמו. אין להפוך המלצה קודמת או סיכום מודל לעובדת רכישה/צריכה. מסקנה סמנטית מתמשכת שהמודל מייצר, אם נדרש, חייבת להיות typed, מוגבלת לאפשרויות חוקיות, קשורה לראיות וניתנת לביטול. אין ליצור שיחת LLM נוספת רק לשם סיכום טקסט.
- **M03:** לתקן/למחוק תובנות בעת undo, merge, split, שינוי יחידה, שינוי scope, שינוי גרסה או קבלת אירועים באיחור. לנצל cache ו־incremental recompute, עם אפשרות full rebuild להשוואת עקביות. אפשר להשתמש בכל ההיסטוריה המקומית הזמינה לחישוב מסוכם; לא להרחיב retention או payload חיצוני ללא הצדקה והסכמה קיימת.
- **M04:** זיכרון ריק או לא יציב אינו כישלון. למוצרים חדשים ולדפוסים שהשתנו יש יותר אי־ודאות. להימנע מהסקת העדפות קבועות, אירועי חיים או מאפיינים אישיים רגישים. לא לחשוף API לאפליקציות אחרות במשימה זו.

## 7. Decision Contract — C01–C05

- **C01:** לשמר את ממשק הספקים הקיים, המודל הנבחר בהגדרות, הרשאות ושליחת מידע מינימלית. לא להחליף Jev/OpenRouter או ספק אחר ללא הוראה, ולא להמציא יכולת של ספק. לקרוא את חוזה ה־API העדכני ולבחון את adapter בפועל. בספקים של bounded choice יש לממש בחירה מוגבלת; אין לדרוש JSON חופשי, rationale או probability אם אינם נתמכים.
- **C02:** כל החלטה מקבלת context של scope, asOf, horizon, רשימה פעילה (הבחנה בין ידני למומלץ), זהויות זכאיות, ראיות, משוב רלוונטי, היסטוריה מדוגמת וגרסאות. להסביר למודל את מטרת החיסכון בעומס מחשבתי, מחיר false positive, חוסר הוודאות במלאי, האפשרות לבחור אפס מוצרים והאיסור להמציא עובדות. לא לסנן סמנטית באמצעות סף מקומי שרירותי לפני שהמודל רואה מועמדים. מניעת כפילות/פריט פעיל/דחייה בתוקף היא invariant חוקי, לא תחזית.
- **C03:** חוזה לוגי של פלט: `none` או החלטת המלצה הכוללת `candidateID`, `quantityChoice` חוקית (או שימוש מפורש בברירת כמות בטוחה), horizon/batch metadata; אופציונלית reason category והפניות לראיות אם הפרוטוקול מאפשר. למודל מותר לבחור רק IDs ואפשרויות כמות מתוך הקלט. אם אין תמיכה בשדות הללו, להשתמש בשאלות bounded נוספות או ברירת הכמות הקיימת ולתעד את המגבלה. אין לייחס rationale למודל שלא החזיר אותו. מועד ההמלצה יכול להיגזר מחלון ההחלטה וה־refresh הבא בלי שהספק יחזיר תאריך חופשי.
- **C04:** לשמר בחירת `none` כתשובה תקינה בכל שלב. אין מינימום המלצות. לשמר את cap המוצר הקיים (התיעוד הישן מתאר עד 5; לוודא בקוד). אם יש cap ספק, לחלק באופן דטרמיניסטי למקבצים, לתעד coverage ולהשוות מנצחים באמצעות מודל; לא להשוות probabilities בין שאלות בלתי תלויות כאילו הן דירוג גלובלי. בדיקת order/group sensitivity. אין לפרסם batch חלקי כאילו כיסה את כל המועמדים; אם מוגבל תקציבית, להציג רק batch שלם לפי חוזה מוגדר או לשמר cache בטוח ולתזמן המשך.
- **C05:** `DecisionBatch` יכלול generation/scope, input digest, data watermark, provider/model, prompt/schema/feature versions, generatedAt, validUntil, status והמלצות. פרוטוקול typed validation: IDs מוכרים, scope חוקי, כמות חיובית ותואמת יחידה, ללא כפילויות, ללא תוצאות זרות, ללא פריט שנרכש/אומץ/נדחה מאז הבקשה. invalid/partial/refusal/timeout אינם `none`. הוראות זדוניות המופיעות בשמות מוצרים הן נתונים בלבד, לא הנחיות. אין לוגים של API keys או payload אישי גולמי.

## 8. Living List lifecycle — L01–L04

- **L01:** לממש שיבוץ/עדכון אטומי דרך מנגנון The Living List הקיים, עם identity/version dedup ו־stable IDs. לא למחוק וליצור מחדש את כל הרשימה על כל תשובה. המלצה אינה פריט ידני, ורק פעולה קיימת של המשתמש יכולה להפוך אותה לפריט בבעלותו. אין לשנות route learning, סדר ידני, קטגוריות קיימות או scroll anchor. אין ריצוד או קפיצה של רשימה תוך כדי שימוש. לטפל בעדכון מאוחר בסביבה משותפת מבלי לדרוס עריכה של משתמש אחר.
- **L02:** מחיקת המלצה בפעולה הקיימת מסירה אותה מיידית מכל התצוגות, גם offline; לשמור suppression משותף לפי scope+canonical identity ומועד. לא להחזיר אותה באותו מחזור החלטה. לשמר cooldown הקיים או להגדיר ברירת בטיחות של 72 שעות כאשר אין כזה, ולבחון חלופות בניסוי. הוספה ידנית מפורשת תמיד מותרת. לא להפוך הסרה לרשימה שחורה נצחית; לאחר תקופת הדחייה ניתן לשקול מחדש עם הראיות. מחיקה של פריט ידני אינה feedback של המלצה.
- **L03:** להימנע מ־churn: לשמר המלצה תקפה קיימת כאשר refresh לא הצליח; להבחין בין batch `none` תקין להיעדר batch. להחיל invalidation ו־expiry על המלצות מערכת בלבד, לא על פריטים בבעלות המשתמש. לא להסיר או להחזיר המלצה עקב חילופי ranking זניחים; לשמר stable projection ולהשתמש במנגנוני lifecycle הקיימים, עם TTL מוגדר ולא אינסופי. כל שינוי מול הרשימה הפעילה נבדק שוב ברגע ה־commit.
- **L04:** להבטיח parity בין iPhone/iPad/Watch/widgets ופעולות קיימות. תהליך המודל אינו נדרש לפעולת check-off, מחיקה או הקלדה. לנצל את ה־sync וה־snapshot הקיימים. משתמש מקבל שיתוף אינו חייב להגדיר מפתח אישי כדי לראות batch מורשה. לשמור החלטות ו־feedback בנתיב שיתוף חוקי; לבדוק ביטול הרשאה, offline convergence וסנכרון כפול.

## 9. Refresh, privacy & operations — R01–R05

- **R01:** לתאם refresh ב־single-flight לפי scope, debounce, input digest, freshness ו־authorization generation. טריגרים: רכישה/undo, שינוי משמעותי ברשימה, משוב, מידע שהגיע ב־sync, חלוף זמן/מעבר יום, foreground והזדמנות רקע זמינה. אין קריאה לכל הקלדה, גלילה או פתיחת row. לדחות תוצאה מיושנת ולתזמן מחדש אם evidence השתנה. להפריד חישוב מקומי מהפעלת ספק.
- **R02:** לנצל BGAppRefreshTask/מנגנוני רקע קיימים ככל שמותר, ללא background modes לא מוצדקים. iOS אינו מבטיח wake-up בזמן מסוים, ולכן אין להבטיח מילוי רשימה בדיוק בחצות או כאשר כל המכשירים סגורים. אם לא ניתנה הזדמנות לריצה, להשלים refresh בהזדמנות הבאה. אין להקים שרת חדש כדי לעקוף זאת. אם קיימת תשתית מורשית, לבחון אותה אך לא להרחיב את תחום העברת המידע.
- **R03:** להגדיר בעלות refresh בהתאם ל־sponsorship הקיים כדי לא להריץ ספק מכל מכשיר. מגבלת עלויות לפי ניסיונות HTTP אמיתיים, כולל כישלונות ואצוות, וגם לפי tokens/usage כשהספק מדווח. ברירת ניסוי: לכל היותר 4 מחזורי תחזית ו־24 ניסיונות HTTP ליום מקומי ל־scope (או המגבלה הקיימת אם היא מחמירה יותר), cooldown רגיל של 6 שעות; שינויים משמעותיים יכולים לעורר מוקדם יותר בגבולות התקציב. אלה ערכי פתיחה לבחינה ולא SLA. retries עם backoff+jitter, לכבד Retry-After, לא לנסות מחדש ללא סוף. לא להציג עלות כספית כשאין מידע usage ותעריף מאומת. לתעד tradeoff בין coverage, latency ועלות.
- **R04:** privacy by design: מפתח ב־Keychain, הסכמה ובקרות קיימות; מזהים זמניים לבקשות חיצוניות, ללא שם רשימה/חשבון/תמונות/הערות/זמן קנייה מדויק אלא אם חיוני ומאושר. לא לשלוח household memory גולמי או נתוני צד שלישי. לא להעלות diagnostics אמיתי למאגר ציבורי/פרטי או ל־CI; רק fixtures סינתטיים או מקור שהורשה במפורש, עם צמצום מידע.
- **R05:** diagnostics פנימיים דרך מנגנון קיים, export או CLI/test harness בלבד. לתעד מספר מועמדים, coverage, גרסאות, data quality, invalidation, model outcomes, batch age, refresh trigger, HTTP count, usage, latency, failures, cancellations ומדדי churn. להפריד provider failure מ־valid empty. לא להוסיף UI. rollback באמצעות גרסת strategy/feature gate פנימי ושמירת תאימות לאחור, ללא מסך הגדרה חדש.

## 10. הערכה מדעית — V01–V06

### 10.1 ניסויים והשוואות

- **V01:** לממש replay harness שמשתמש באותו Evidence Engine ו־DecisionContextBuilder של production, עם injected clock וממשק provider מוקלט/mock עבור בדיקות דטרמיניסטיות. בהשוואת איכות מודלים אמיתית יש לבצע קריאות ספק מורשות או להשתמש בתשובות אמיתיות שהוקלטו לתנאי זהים; fixtures אינם ראיה לאיכות החיזוי. לא לייצר replay עם ידע שעדיין לא היה קיים.
- **V02:** להשוות על אותו eligibility, as-of, horizon, cap והיסטוריה זמינה: A — תדירות אישית (personal popularity); B — תדירות משוקללת בזמן + מרווח/כמות robust; C — Decision Model הקיים; D — challenger מבוסס ראיות וזיכרון. A/B משמשים ניסוי בלבד, לא fallback למשתמש. לבצע ablation לפחות raw-only מול evidence+raw, ובהינתן מספיק מידע לבחון תוספת feedback/seasonality/association. לוודא שמודל קיים וחדש מקבלים אותו תקציב פריטים ושאין יתרון מלאכותי עקב סינון שונה.
- **V03:** rolling-origin evaluation על פני נקודות זמן קבועות מראש או הזדמנויות refresh מתועדות; לקבוע חלונות 3 ו־7 ימים וכן next observed basket כמדד משני. split כרונולוגי לפיתוח/validation/test, בחירת פרמטרים על validation בלבד; test סופי נעול. להימנע מ־leakage של aliases שנקבעו בעתיד, corrections מאוחרים, משוב עתידי, חישובי features על כל ההיסטוריה, מזהים עתידיים או שימוש בגרסה חדשה של זיכרון בנקודת עבר. אם לא ניתן לשחזר list state/feedback as-of, לסמן purchase-only replay, לא להמציא list state. לנפות origins ללא תצפית מלאה עד סוף horizon, ולדווח כמה נופו; ימים ללא קנייה מתועדת אינם ראיה ודאית שאין צורך בבית.

### 10.2 מדדי איכות

- **V04:** לדווח numerator/denominator, גודל מדגם, חלונות, repeat-only coverage ו־unknowns. `Precision@K = hits / emitted recommendations`, `Recall@K = hits / eligible observed future purchases`; מדדים על זהויות ייחודיות בכל origin ובנוסף recommendation episodes כדי לא לספור אותה המלצה 7 פעמים. במקרה denominator=0 לדווח N/A, לא 100%. למדוד גם abstention/empty rate, lead time, quantity MAE ביחידות תואמות בלבד, dismissal rate, resurfacing, churn, latency, עלות וניסיונות. אם יש probabilities מכוילות, Brier score ורמת calibration על מרחב מועמדים אחיד; אם לא — N/A. לא להשוות score שרירותי להסתברות.
- **V05:** online product metrics: שיעור אימוץ ורכישה, שיעור הסרה לאחר חשיפה/שיבוץ, שיעור מוצרי צורך שנוספו ידנית לפני המלצה, lead time של המלצה ביחס לקנייה, שינוי כמות. למדוד proxy של חיסכון בהוספות ידניות על סמך episodes עם מקור ידוע ולא לטעון סיבתיות. רכישה בעקבות המלצה אינה הוכחה שהמוצר היה חסר; exposure bias ו־feedback loops קיימים. להבחין בין unseen, no interaction, expiry, explicit dismissal ו־purchase. למדוד על פני שבועות ועם אותם scopes, לא למדוד engagement כיעד.
- **V06 — Release gate:** אפס הפרות אינווריאנטים ו־regressions ידועים. בהערכת איכות אמיתית, challenger צריך להראות שיפור ב־precision/coverage tradeoff מול C ו־A/B, ללא עלייה בלתי מוצדקת ב־churn ובעלות. להציע יעד ניסויי של שיפור recall יחסי 10% ללא ירידת precision, או שיפור precision ב־5 נקודות אחוז ללא ירידת recall (בהתאם לנתוני baseline); לתעד paired deltas ומדגם/אי־ודאות, למשל bootstrap ברמת trip/week ולא התייחסות ל־origins חופפים כעצמאיים. אלה מטרות פתיחה, לא רף שהוכח במחקר. אם אין מידע מספיק או אין גישה לספק, לא להכריז על שיפור מוכח. להפעיל challenger במצב shadow/internal gate, לא לפרסם החלטותיו עד שיוכח שהוא ראוי לכך; לשמר strategy הקיימת כ־rollback. לא לעכב הפצת שיפורי תשתית בטוחים בגלל היעדר מדגם — אבל לא להציג shadow כפעיל. אין להפעיל shadow שעולה כסף או שולח מידע בלי הסכמה ותקציב מתאימים.

## 11. בדיקות קבלה — Q01–Q05

**Q01 — Domain and evidence:** fixtures סינתטיים ניתנים לשחזור: חלב כל 5 ימים; רכישת כמות חריגה; אורז בתפזורת; נייר טואלט בכמות גדולה; מוצר חד־פעמי; מוצר עם רכישה אחת; שינוי הרגל; aliases תואמים וסותרים; יחידות לא תואמות; 2 רכישות באותו סל; דפוס לקראת שבת; חג עם דגימה יחידה; מרווח censored; חוסר נתונים; סוף שבוע ו־DST. לאמת שאין ״אפס מלאי״ מומצא ואין המלצה רק מכוח fixture hardcode.

**Q02 — Decision & errors:** mock provider לבחירה תקינה/none, cap, multiple groups, unknown ID, invalid quantity, malformed/partial answers, 401/403/429/5xx/timeout, cancellation, budget exhaustion, stale digest, consent revoked, name injection. בדיקת שחזור cache תקף וחוסר fallback סמנטי מקומי. לבדוק בחירה אמיתית של ספקים זמינים באמצעות synthetic evidence בלבד כאשר אין הרשאת נתונים אמיתיים.

**Q03 — Synchronization:** מחיקה מהשעון בזמן offline, המלצה ישנה מגיעה אחרי מחיקה, add ידני בזמן בקשה, אימוץ לפני sync, purchase+undo, שני מכשירים פועלים יחד, שינוי alias, list/account switch, ביטול שיתוף, migration מגרסאות קודמות, reinstall/restore לפי תמיכה קיימת. לוודא שאף פריט ידני לא נמחק או משתנה, אין כפילות, ושני מכשירים מתכנסים. לבצע בדיקות פיזיות ככל שהגישה מאפשרת; אחרת לספק הוראות מדויקות למשתמש.

**Q04 — UX/performance:** להשוות לפני/אחרי מבחינת תצוגת הרשימה, swipe delete, top scroll, RTL, Dynamic Type, accessibility, iPad, Watch, widgets וממשק ללא רשת. בדיקת stable IDs, איסור invalidation מעגלית, אי־חסימת main actor, no network on scroll, atomic updates. לא לבצע redesign. להריץ build/test ו־CI לפי התשתית הקיימת, לתעד בדיוק מה הורץ, היכן ובאיזה SHA.

**Q05 — Evaluation correctness:** לבדוק במכוון future leakage, late event, missing exposure, unknown denominator, overlapping horizons, empty output, duplicate repeated recommendation, probability bounds, deterministic rebuild לעומת incremental, שינוי timezone ו־version. להפיק report בר־שחזור עם מדדים אמיתיים כשיש נתונים מורשים; אחרת לסמן synthetic / unavailable ולא להמציא מספרים.

## 12. תכנית מימוש והפצה — S01–S04

1. **S01 — Audit and baseline:** לסקור main, לשמור baseline behavior, להכין fixtures ו־replay ראשוני, מטריצת עקיבות והערכת סיכונים. לתקן תחילה ליקויים במידע שנאסף אם הם חוסמים חיזוי.
2. **S02 — Vertical slice:** לממש canonical event projection, evidence engine, memory ו־typed decision context, provider adapter, validation, feedback, refresh ולחבר ל־Living List הקיים. להגן על feature gates ו־compatibility. לא לעצור בשלב מסמך, scaffolding, שינוי prompt בלבד או POC.
3. **S03 — Verification:** להריץ בדיקות, baselines, ablations והערכת challenger ככל שניתן. לנתח כשלים ולתקן. לסגור מטריצת עקיבות עם קישורים לקוד ולמבחנים, לסמן כל סעיף שלא הוכח. לספק migration/rollback notes והערכת צריכת ספק. לא להחליף strategy יציבה אם quality gate לא עבר.
4. **S04 — Ship:** להמשיך דרך CI הקיים, PR או מנגנון השחרור הנהוג במאגר, merge כאשר הבדיקות וההרשאות מאפשרות, ולהפיץ build ל־TestFlight לכל הבודקים הקיימים באמצעות התשתית והראנר הקיימים ככל שניתן. ללא עקיפת הגנות או שימוש במפתחות שאינם מורשים. לא להכריז על הפצה עד ש־build/processing/distribution נבדקו בפועל; לדווח מה זמין, גרסה/build/SHA, קישור CI, קבוצות בדיקה וסטטוס. בדיקות מכשיר שלא ניתן לבצע לבד להשאיר כצ'קליסט קצר לאחר ההפצה. אם יש חסם אמיתי, להשלים את כל שאר העבודה ולציין בדיוק מה חסר. לא לבקש אישור על החלטות מימוש שגרתיות.

### Definition of Done

- כל P/A/D/E/T/M/C/L/R/V/Q/S דרישות ממופות ומסומנות: implemented / verified / blocked, עם ראיה וקישורים.
- מערכת החיזוי מקבלת ראיות מובנות ויכולה ללמוד מנתוני הקניות בלבד; החלטות סופיות נותרות ב־Decision Model.
- חוויית המשתמש הקיימת לא משתנה; אין פגיעה בפריטים ידניים, offline, סנכרון או גלילה.
- תשתית replay אמיתית ו־baseline comparison קיימות בקוד; כל טענה על איכות מגובה בנתונים או מסומנת כלא מוכחת.
- הפצה מאומתת ככל שההרשאות וה־CI מאפשרים; הבחנה מפורשת בין קוד ששוחרר לבין challenger פעיל בפועל.

## 13. מקורות והצדקה מקצועית

המחקרים להלן מנחים את הניסוי והארכיטקטורה, לא מספקים הבטחת דיוק עבור משק בית יחיד. אין חובה להעתיק את המודל שלהם. בחירת חלונות, caps, budget, cooldown ויעדי gate במסמך היא החלטת תכנון ראשונית שיש לבחון מול baseline.

1. Hu, He, Gao & Zhang, **Modeling Personalized Item Frequency Information for Next-basket Recommendation**, SIGIR 2020. [arXiv](https://arxiv.org/abs/2006.00556) · [University of Minnesota](https://experts.umn.edu/en/publications/modeling-personalized-item-frequency-information-for-next-basket-/). תדירות אישית ומשקל זמן כבסיס חזק. אין לאמץ את KNN הבין־משתמשי ללא אוכלוסיית משתמשים וראיות מתאימות.
2. Ariannezhad et al., **ReCANet: A Repeat Consumption-Aware Neural Network for Next Basket Recommendation in Grocery Shopping**, SIGIR 2022. [Proceedings](https://sigir.org/sigir2022/program/proceedings/). הבחנה בין צריכה חוזרת לגילוי פריטים; השראה לראיות temporal/repeat, לא הצדקה לאימון רשת על בית יחיד.
3. **Repeat-Explore-Aware Grocery Next-Basket Recommendation with Time-Decayed LightGCN**, Future Internet, 2026. [Article](https://www.mdpi.com/1999-5903/18/7/348). השוואת שיטות חזרתיות/גילוי ובסיסים פשוטים; מדידת repeat coverage בנפרד. אצלנו המלצות מוגבלות לקטלוג מוכר.
4. **Timing-Aware Repurchase Prediction for Web-Scale E-Commerce: Survival Models for Multi-Surface Grocery Recommendation**, 2026, preprint. [arXiv](https://arxiv.org/abs/2608.28393). השראה לחיזוי זמן לרכישה; scale ותנאי הנתונים שונים, ולכן נדרש ניסוי מקומי ולא יישום עיוור.
5. Hyndman & Athanasopoulos, **Forecasting: Principles and Practice**, 3rd ed., §5.10. [Time series cross-validation](https://otexts.com/fpptr/tscv.html). Rolling forecasting origin; מניעת שימוש בעתיד בתהליך ההערכה.
6. **Offline recommender system evaluation: Challenges and new directions**, AI Magazine, 2022. [DOI](https://doi.org/10.1002/aaai.12051). הטיות חשיפה, מטרות המערכת ומגבלות הערכה אופליין.
7. **A sampling approach to Debiasing the offline evaluation of recommender systems**, 2021. [DOI](https://doi.org/10.1007/s10844-021-00651-y). משוב תלוי חשיפה; רכישת פריט מומלץ אינה מדידה בלתי מוטה של צורך.
8. Apple Developer Documentation, [BGTaskRequest.earliestBeginDate](https://developer.apple.com/documentation/backgroundtasks/bgtaskrequest/earliestbegindate?language=objc). מגבלת תזמון משימות רקע.
9. תיעוד הפרויקט: [Decision Providers](https://github.com/Chaimalov/probably-groceries/blob/main/docs/DECISION-PROVIDERS.md), [Prediction](https://github.com/Chaimalov/probably-groceries/blob/main/docs/PREDICTION.md), [Architecture](https://github.com/Chaimalov/probably-groceries/blob/main/docs/ARCHITECTURE.md), [The Living List #51](https://github.com/Chaimalov/probably-groceries/issues/51). לאמת מול הקוד העדכני.

---

**מבחן המוצר:** בני הבית פותחים בדיוק את אותה הרשימה המוכרת, אך צריכים להיזכר בפחות מוצרים. המודל עובד בשבילם, לא הם בשביל המודל.
