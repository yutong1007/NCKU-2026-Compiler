/* Definition section */
%option yymore
%{
    #include <utf8.c/utf8.h>
    #include "chinese_number.h"
    #include "compiler_util.h"

    #define YY_NO_UNPUT
    #define YY_NO_INPUT

    int yycolumnUtf8, yylengUtf8, yytokenLine = 1;
    utf8_string yytextUtf8;

    int savedTokenLine = 1;
    int savedTokenColumn = 1;

    // scanner helper function
    // \n next line
    static inline void updateNewline() {
        // TODO: Update the line number and column number
        // line number + 1, column number = 0 (start from first char)
        yytokenLine++; 
        yycolumnUtf8 = 0;
    }

    /* Calculates UTF-8 character length to update the column counters */
    // after match yytext, update next token start position (column number)
    static inline void processUtf8Char() {
        yytextUtf8 = make_utf8_string(yytext);
        if (yytextUtf8.str) {
            // TODO: Calculate the column number
            // call utf8 function
            yylengUtf8 = (int)utf8_char_count(yytextUtf8);
            yycolumnUtf8 += yylengUtf8;
        }
    }

    /* Appends the next matched token and reverting the column counters to the start of the string */
    static inline void yymore_utf8() {
        // token not finish, next match will connect after this token
        yymore();
        if (yytextUtf8.str) {
            // TODO: Reset column
            yycolumnUtf8 = yycolumnUtf8 - yylengUtf8;
        }
    }

    #define YY_USER_ACTION \
        processUtf8Char();

    #define PRINT_TOKEN(format, ...) printf("%d:%d: " format "\n", yytokenLine, yycolumnUtf8 - yylengUtf8 + 1, __VA_ARGS__)

    /* Extracts string from the current token by specified padding */
    // ex : read 「甲」, print 甲
    // 「」 is 3 bytes in utf8
    char* trimStringToken(int paddLen) {
        static char cache[100];
        // TODO: Slice the string and copy
        // skip first and last 3 bytes
        char* start = yytext + paddLen;
        int len = strlen(yytext) - 2 * paddLen;
        strncpy(cache, start, len);
        cache[len] = '\0';
        return cache;
    }
%}

/* Define regular expression label */
digit ("零"|"一"|"二"|"兩"|"三"|"四"|"五"|"六"|"七"|"八"|"九"|"十"|"百"|"千"|"萬"|"億"|"·")

UTF8_BOM "\357\273\277"

ASCII   [\x00-\x7f]
U       [\x80-\xbf]

B2      [\xC2-\xDF]{U}
B3_1    \xE0[\xA0-\xBF]{U}
B3_2    [\xE1-\xEC]{U}{U}
B3_3    \xED[\x80-\x9F]{U}
B3_4    [\xEE-\xEF]{U}{U}
B4_1    \xF0[\x90-\xBF]{U}{U}
B4_2    [\xF1-\xF3]{U}{U}{U}
B4_3    \xF4[\x80-\x8F]{U}{U}

/* ALL UTF-8 https://www.w3.org/2005/03/23-lex-U#charRange
  {ASCII}
| ([\xC2-\xDF] {U})
| ( \xE0       [\xA0-\xBF]{U})
| ([\xE1-\xEC] {U}{U})
| ( \xED       [\x80-\x9F]{U})
| ([\xEE-\xEF] {U}{U})
| ( \xF0       [\x90-\xBF]{U}{U})
| ([\xF1-\xF3] {U}{U}{U})
| ( \xF4       [\x80-\x8F]{U}{U})
*/

ALL_UTF8 {ASCII}|{B2}|{B3_1}|{B3_2}|{B3_3}|{B3_4}|{B4_1}|{B4_2}|{B4_3}

B3_2_EXCLUDE_QUO ([\xE1-\xE2]{U}{U})|(\xE3\x80[\x80-\x8C\x8E-\xBF])|(\xE3[\x81-\xBF]{U})|([\xE4-\xEC]{U}{U})

EXCLUDE_QUO [\x20-\x7E]|{B2}|{B3_1}|{B3_2_EXCLUDE_QUO}|{B3_3}|{B3_4}|{B4_1}|{B4_2}|{B4_3}

%option yylineno
%x IDENT_CON
%x STR_CON
%x STR_WAIT


 /* Rules section */
%%

<INITIAL>"「"        { BEGIN(IDENT_CON); yymore_utf8(); }
<IDENT_CON>"」"    { BEGIN(INITIAL); PRINT_TOKEN("IDENT '%s'", trimStringToken(3)); }
<IDENT_CON>\r?\n    { yymore_utf8(); updateNewline();}
<IDENT_CON>{EXCLUDE_QUO}+    { yymore_utf8();}

{digit}+ {
    int startLine   = yytokenLine;
    int startColumn = yycolumnUtf8 - yylengUtf8 + 1;

    ScientificNotation sci;
    chineseToArabic(yytext, &sci); 

    double val = sciToDouble(&sci);
        
    // 判斷是否為整數
    if (fmod(val, 1.0) == 0) {
        // 如果是整數，用 %.0f 或是 %g 去掉小數點
        printf("%d:%d: NUMBER_LIT %.0f\n", startLine, startColumn, val);
    } else {
        // 如果是浮點數（如 1.2），用 %g 或是預設格式
        printf("%d:%d: NUMBER_LIT %g\n", startLine, startColumn, val);
    }  
}

"注曰"|"疏曰"|"批曰" { PRINT_TOKEN("COMMENT %s", yytext); BEGIN(STR_WAIT); }
"曰" { 
    PRINT_TOKEN("SAID %s", yytext); 
    BEGIN(STR_WAIT);
}
"言" {
    PRINT_TOKEN("VAR_TYPE %s", yytext);
    BEGIN(STR_WAIT);
}
"以" {
    PRINT_TOKEN("%s", "->");
    BEGIN(STR_WAIT);
}
"夫" {
    PRINT_TOKEN("THOSE %s", yytext);
    BEGIN(STR_WAIT);
}


<STR_WAIT>"「「"   { savedTokenLine = yytokenLine; savedTokenColumn = yycolumnUtf8 - yylengUtf8 + 1; BEGIN(STR_CON); yymore_utf8(); }
<STR_WAIT>[ \t]+ {}
<STR_WAIT>\r?\n  { updateNewline();}
<STR_WAIT>.        { 
    /* 防呆：如果注曰後面不是「「，把字退回去並回到 INITIAL */
    yyless(0); 
    BEGIN(INITIAL); 
}
<STR_WAIT>("。"|"，") { 
    /* 跳過標點符號，留在 STR_WAIT */
}

<STR_CON>"」」"            { BEGIN(INITIAL); printf("%d:%d: STR_LIT \"%s\"\n", savedTokenLine, savedTokenColumn, trimStringToken(6)); }
<STR_CON>"」"  { yymore_utf8(); }
<STR_CON>\r?\n          { yymore_utf8(); updateNewline(); }
<STR_CON>{EXCLUDE_QUO}+ { yymore_utf8(); }

"。" {} /* No meaning, skip */
"，" {}


"名之曰" { PRINT_TOKEN("NAME_IT %s", yytext); }

"今有" { PRINT_TOKEN("HERE_ARE %s", yytext); }
"吾有" { PRINT_TOKEN("HERE_ARE %s", yytext); }
"有"  { PRINT_TOKEN("HERE_IS_A %s", yytext); }

"爻" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"數" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"言" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"元" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"列" { PRINT_TOKEN("VAR_TYPE %s", yytext); }
"術" { PRINT_TOKEN("VAR_TYPE_FUNC %s", yytext); }

"陽" { PRINT_TOKEN("BOOL_LIT %s", "true"); }
"陰" { PRINT_TOKEN("BOOL_LIT %s", "false"); }


"曰" { PRINT_TOKEN("SAID %s", yytext); }
"昔之" { PRINT_TOKEN("PAST %s", yytext); }
"者" { PRINT_TOKEN("TOPIC %s", yytext); }
"今" { PRINT_TOKEN("SET %s", yytext); }
"其" { PRINT_TOKEN("ITS %s", yytext); }
"是矣" { PRINT_TOKEN("IS_THUS %s", yytext); }


"加" { PRINT_TOKEN("EXP_MATH %s", "+"); }
"減" { PRINT_TOKEN("EXP_MATH %s", "-"); }
"乘" { PRINT_TOKEN("EXP_MATH %s", "*"); }
"除" { PRINT_TOKEN("EXP_MATH %s", "/"); }
"所餘幾何" { PRINT_TOKEN("EXP_MATH_OP %s", "%"); }
"以" { PRINT_TOKEN("%s", "->"); }
"於" { PRINT_TOKEN("%s", "<-"); }
"大於" { PRINT_TOKEN("EXP_LOGIC %s", ">"); }
"小於" { PRINT_TOKEN("EXP_LOGIC %s", "<"); }
"不大於" { PRINT_TOKEN("EXP_LOGIC %s", "<="); }
"不小於" { PRINT_TOKEN("EXP_LOGIC %s", ">="); }
"等於" { PRINT_TOKEN("EXP_LOGIC %s", "=="); }
"中有陽乎" { PRINT_TOKEN("EXP_LOGIC %s", "||"); }
"中無陰乎" { PRINT_TOKEN("EXP_LOGIC %s", "&&"); }


"若" { PRINT_TOKEN("IF %s", yytext); }
"或若" { PRINT_TOKEN("ELSE_IF %s", yytext); }
"若非" { PRINT_TOKEN("ELSE %s", yytext); }
"為是" { PRINT_TOKEN("FOR %s", yytext); }
"遍" { PRINT_TOKEN("TIMES %s", yytext); }
"恆為是" { PRINT_TOKEN("WHILE_TRUE %s", yytext); }
"乃止" { PRINT_TOKEN("BREAK %s", yytext); }
"乃得" { PRINT_TOKEN("RETURN %s", yytext); }
"云云"|"也"|"矣" {PRINT_TOKEN("END %s", yytext); }


"之" { PRINT_TOKEN("INDEX %s", yytext); }
"充" { PRINT_TOKEN("PUSH %s", yytext); }
"之長" { PRINT_TOKEN("LENGTH %s", yytext); }
"夫" { PRINT_TOKEN("THOSE %s", yytext); }
"書之" {PRINT_TOKEN("PRINT %s", yytext); }
"取" { PRINT_TOKEN("TAKE %s", yytext); }

"欲行是術" { PRINT_TOKEN("TO_PERFORM_FUNC %s", yytext); }
"必先得" { PRINT_TOKEN("REQUIRE_ARGS %s", yytext); }
"乃行是術曰"|"乃是術曰" { PRINT_TOKEN("FUNC_BEGIN %s", yytext); }
"是謂" { PRINT_TOKEN("FUNC_END_FOR %s", yytext); }
"之術也" { PRINT_TOKEN("FUNC_END %s", yytext); }
"施" { PRINT_TOKEN("CALL %s", yytext); }

[ \t]+      {}
\r?\n       { updateNewline(); }
{UTF8_BOM}  { yycolumnUtf8 -= yylengUtf8; /* Skip UTF-8 BOM */ }

<<EOF>>     { yyterminate(); }

{ALL_UTF8} { PRINT_TOKEN("UNKNOWN CHAR %s", yytext); }
. { PRINT_TOKEN("UNKNOWN CHAR %s", yytext); }

%%
/*  C Code section */
int yywrap(void) {
    return 1;
}