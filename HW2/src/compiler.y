/* Definition section */
%code requires {
    # define YYLTYPE_IS_DECLARED 1
    # define YYLTYPE_IS_TRIVIAL 1
}

%{
    #include "compiler_util.h"
    #include "main.h"
    #include "expression.h"
    #include "value_data.h"
    #include "scope.h"
    #include "control/for.h"
    #include "control/if.h"
    #include "control/while.h"
    #include "control/function.h"
    static ObjectType currentFunctionParamType = OBJECT_TYPE_UNDEFINED;
%}

%define parse.error custom
%locations

/* Variable or self-defined structure */
%union {
    ObjectType var_type;

    bool b_var;
    ScientificNotation n_var;
    char *s_var;

    Object obj_val;
    ValueData val_data;

    FuncCallInfo* func_call;

    bool exp_left;
    ExpOp exp_op;
}

/* Token — quick start 最小集合，實作各規則時依需要自行補充 */
%token COMMENT
%token HERE_ARE HERE_IS_A SAID NAME_IT
%token PAST TOPIC SET ITS IS_THUS
%token PRINT RETURN
%token IF ELSE_IF ELSE FOR TIMES WHILE_TRUE BREAK END
%token INDEX PUSH LENGTH THOSE TAKE
%token TO_PERFORM_FUNC REQUIRE_ARGS FUNC_BEGIN FUNC_END_FOR FUNC_END CALL TO_CALL

%token <n_var> NUMBER_LIT
%token <b_var> BOOL_LIT
%token <var_type> VAR_TYPE VAR_TYPE_FUNC
%token <s_var> STR_LIT IDENT
%token <exp_op> EXP_MATH_OP EXP_MATH_MOD_OP EXP_LOGIC_OP EXP_BINARY_LOGIC_OP
%token <exp_left> EXP_PREPOSITION

/* %left 範例 — ValueStmt 實作時視衝突補充 */
%left INDEX

/* Nonterminal with return — 實作子規則時依需要自行補充 */
%type <val_data> CreateValueDataListStmt
%type <obj_val> ExpressionChainStmt ExpressionStmt ExpressionNextStmt
%type <obj_val> ValueLiteralOrLastStmt ValueStmt ThoseValueStmt
%type <obj_val> ValueLiteralStmt VariableStmt LitOrVarStmt

/* For Return — 用於已提供的 ReturnStmt，詳見 YACC_CHEATSHEET.md §優先序宣告 */
%nonassoc LOWER_THAN_EXPR
%nonassoc RETURN

/* Yacc will start at this nonterminal */
%start Program
%%
/* Grammar section */

/*
$1：右邊第一個符號的值，這裡是 NUMBER_LIT
$$：這條規則的回傳值，也就是 ValueLiteralStmt
@1：右邊第一個符號的位置資訊，line / column
@$：整條規則的位置資訊
*/

/* Scope */
Program
    : GlobalScopeStmt
;

GlobalScopeStmt
    : BodyListStmt
;

/* Scope Body */
BodyListStmt
    : BodyListStmt BodyStmt
    |
;

BodyStmt
    : COMMENT STR_LIT
    | OperationStmt
    | ConditionStmt
    | FunctionStmt
;

/* Function */
/* TODO: 函式定義
 * 登錄函式符號、推入 context/scope、逐一登錄參數、結束後彈出。
 * 函式：func_define, func_defineBody, func_defineBodyEnd, func_defineAddParam
 * 注意：參數型別需透過 $<var_type>0 跨規則傳遞；參數列與參數名稱各自是一層規則
 */

/*
1. Declare function name : symbol -> scope
2. Function body : create function scope
3. Function end : IR
*/
FunctionStmt
    : HERE_ARE NUMBER_LIT VAR_TYPE_FUNC NAME_IT IDENT
        {
            $<obj_val>$ = func_define(&$2, $5);
            if ($<obj_val>$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
      TO_PERFORM_FUNC FunctionArgsStmt FUNC_BEGIN
        {
            if (func_defineBody())
                YYABORT;
        }
      BodyListStmt FUNC_END_FOR IDENT FUNC_END
        {
            if (func_defineBodyEnd(&$<obj_val>6, $13))
                YYABORT;
        }
;

/* empty function */
FunctionArgsStmt
    : 
    | REQUIRE_ARGS FunctionArgListStmt
;

/* 參數型別 */
FunctionArgListStmt
    : NUMBER_LIT VAR_TYPE
        {
            currentFunctionParamType = $2;
        }
      FunctionArgNameListStmt
;

/* one or more function arg */
FunctionArgNameListStmt
    : SAID IDENT
        {
            if (func_defineAddParam(currentFunctionParamType, $2))
                YYABORT;
        }
    | FunctionArgNameListStmt SAID IDENT
        {
            if (func_defineAddParam(currentFunctionParamType, $3))
                YYABORT;
        }
;

/* Condition and Operation */
/* TODO: 控制流（FOR / WHILE / IF-ELSEIF-ELSE）
 * 三種分支，每種都有對應的開始與結束 IR 呼叫。
 * 函式：code_forLoop/End, code_whileLoopStart/End, code_if, code_elseIfLabel, code_elseIf, code_else, code_ifEnd
 * 注意：else-if 與 else 皆為可選；IF 結構由三個子規則組成
 */

/*
For loop :
1. parse ValueStmt get loop times
2. code_forLoop(&$2) : 建立 for scope / 產生 loop entry, header, body
3. parse body
4. ode_forLoopEnd : loop end

while loop :
1. code_whileLoopStart() : 建立 while scope / 產生 loopX.body
2. parse body
3. code_whileLoopEnd(NULL) : back to body

If/else : 
1. parse condition expression $2
2. code_if(&$2) : 檢查 bool / 進入 if true label
3. parse if body
4. parse optional else-if list
5. parse optional else
6. code_ifEnd()
*/
ConditionStmt
    : FOR ValueStmt TIMES
        {
            if (code_forLoop(&$2))
                YYABORT;
        }
      BodyListStmt END
        {
            if (code_forLoopEnd(NULL))
                YYABORT;
        }
    | WHILE_TRUE
        {
            if (code_whileLoopStart())
                YYABORT;
        }
      BodyListStmt END
        {
            if (code_whileLoopEnd(NULL))
                YYABORT;
        }
    | IF ExpressionChainStmt TOPIC
        {
            if (code_if(&$2))
                YYABORT;
        }
      BodyListStmt ElseIfListStmt ElseStmt END
        {
            if (code_ifEnd())
                YYABORT;
        }
;

/* 零個或多個 else-if */
ElseIfListStmt
    :
    | ElseIfListStmt ELSE_IF
        {
            if (code_elseIfLabel())
                YYABORT;
        }
      ExpressionChainStmt TOPIC
        {
            if (code_elseIf(&$4))
                YYABORT;
        }
      BodyListStmt
;
ElseStmt
    :
    | ELSE
        {
            if (code_else())
                YYABORT;
        }
      BodyListStmt
;

/* TODO: 各種操作語句
 * 涵蓋變數宣告、命名、賦值、函式呼叫、陣列 push、印出、return。
 * 函式：object_ValueDataList*, code_createVariable, code_assign, code_stdoutPrint,
 *       code_arrayPush, code_return, code_returnValue,
 *       func_callInit, func_callArgAdd, func_call, func_takeAndCall
 * 注意：函式呼叫分前置（施）與後置（以施）兩種；mid-rule action 用 $0 傳遞中間值；
 *       呼叫結果後可接命名、return、print 或省略
 */
OperationStmt
    : CreateValueDataListStmt
        {
            $<val_data>$ = $1;
        }
      CreateValueDataListTailStmt

    | PAST VariableStmt TOPIC SET ValueStmt IS_THUS
        {
            // 為了 verbose 位置對齊
            YYLTYPE savedLoc = yylloc;
            if ($5.type == OBJECT_TYPE_REGISTER)
                yylloc = @2;

            if (code_assign(&$2, &$5)) {
                yylloc = savedLoc;
                YYABORT;
            }
            yylloc = savedLoc;
        }

    | BREAK
        {
            if (code_break())
                YYABORT;
        }
    | PUSH VariableStmt
        {
            $<obj_val>$ = $2;
        }
      PushItemListStmt
    | ThoseValueStmt
        {
            ValueData data;
            if (object_ValueDataListCreate(OBJECT_TYPE_AUTO, NULL, &data))
                YYABORT;
            if (object_ValueDataListAdd(&data, &$1, &@1)) {
                object_free(&$1);
                object_ValueDataListFree(&data);
                YYABORT;
            }
            object_free(&$1);
            $<val_data>$ = data;
        }
      VariableDefineStmt
        {
            object_ValueDataListFree(&$<val_data>2);
        }
    | ThoseValueStmt PRINT
        {
            ValueData data;
            if (object_ValueDataListCreate(OBJECT_TYPE_AUTO, NULL, &data))
                YYABORT;
            if (object_ValueDataListAdd(&data, &$1, &@1)) {
                object_free(&$1);
                object_ValueDataListFree(&data);
                YYABORT;
            }
            object_free(&$1);
            if (code_stdoutPrint(&data, true)) {
                object_ValueDataListFree(&data);
                YYABORT;
            }
            object_ValueDataListFree(&data);
        }
    | ExpressionChainStmt
        {
            ValueData data;
            if (object_ValueDataListCreate(OBJECT_TYPE_AUTO, NULL, &data))
                YYABORT;

            if (object_ValueDataListAdd(&data, &$1, &@1)) {
                object_ValueDataListFree(&data);
                YYABORT;
            }

            $<val_data>$ = data;
        }
      TAKE NUMBER_LIT TO_CALL VariableStmt
        {
            if (func_takeAndCall(&$4, &$6, &$<val_data>2, &@3)) {
                object_ValueDataListFree(&$<val_data>2);
                YYABORT;
            }

            $<val_data>$ = $<val_data>2;
        }
      FunctionCallResultStmt

    | ExpressionChainStmt
        {
            if (ctx->last_result.type == OBJECT_TYPE_REGISTER)
                object_free(&ctx->last_result);
            ctx->last_result = (Object){ OBJECT_TYPE_REGISTER, .value.symbol = symbol_clone($1.value.symbol)};

            ValueData data;
            if (object_ValueDataListCreate(OBJECT_TYPE_AUTO, NULL, &data))
                YYABORT;
            if (object_ValueDataListAdd(&data, &$1, &@1)) {
                object_ValueDataListFree(&data);
                YYABORT;
            }
            $<val_data>$ = data;
        }
      VariableDefineStmt
        {
            object_ValueDataListFree(&$<val_data>2);
        }
    | ExpressionChainStmt
        {
            if (ctx->last_result.type == OBJECT_TYPE_REGISTER)
                object_free(&ctx->last_result);
            ctx->last_result = (Object){ OBJECT_TYPE_REGISTER, .value.symbol = symbol_clone($1.value.symbol)};
            object_free(&$1);
        }
    | RETURN ValueStmt
        {
            if (code_return(&$2))
                YYABORT;
        }
    | CALL VariableStmt
        {
            $<func_call>$ = func_callInit(&$2);
            if (!$<func_call>$)
                YYABORT;
        }
      EXP_PREPOSITION ValueStmt
        {
            if (func_callArgAdd($<func_call>3, &$5, &@5))
                YYABORT;

            $<func_call>$ = $<func_call>3;
        }
      FunctionCallArgListStmt
        {
            ValueData data = {};
            func_call($<func_call>6, &$2, &data, &@1);
            if (data.valueList.length > 0) {
                Object* ret = data.valueList.head->next->value;

                if (ctx->last_result.type == OBJECT_TYPE_REGISTER)
                    object_free(&ctx->last_result);

                ctx->last_result = (Object){ OBJECT_TYPE_REGISTER, .value.symbol = symbol_clone(ret->value.symbol)};
            }
            $<val_data>$ = data;
        }
      FunctionCallResultStmt
;

FunctionCallArgListStmt
    :
    | FunctionCallArgListStmt EXP_PREPOSITION ValueStmt
        {
            if (func_callArgAdd($<func_call>0, &$3, &@3))
                YYABORT;
        }
;

FunctionCallResultStmt
    : %empty %prec LOWER_THAN_EXPR
        {
            object_ValueDataListFree(&$<val_data>0);
        }
    | PRINT
        {
            if (code_stdoutPrint(&$<val_data>0, true)) {
                object_ValueDataListFree(&$<val_data>0);
                YYABORT;
            }
            object_ValueDataListFree(&$<val_data>0);
        }
    | VariableDefineStmt
        {
            object_ValueDataListFree(&$<val_data>0);
        }
    | RETURN
        {
            if (code_returnValue(&$<val_data>0))
                YYABORT;
        }
;

PushItemListStmt
    : EXP_PREPOSITION ValueStmt
        {
            YYLTYPE savedLoc = yylloc;
            yylloc = @2;

            if (code_arrayPush(&$<obj_val>0, &$2, &@2)) {
                yylloc = savedLoc;
                YYABORT;
            }

            yylloc = savedLoc;
        }
    | PushItemListStmt EXP_PREPOSITION ValueStmt
        {
            YYLTYPE savedLoc = yylloc;
            yylloc = @3;

            if (code_arrayPush(&$<obj_val>0, &$3, &@3)) {
                yylloc = savedLoc;
                YYABORT;
            }

            yylloc = savedLoc;
        }
;

CreateValueDataListTailStmt
    : LitOrVarStmt
        {
            if (object_ValueDataListAdd(&$<val_data>0, &$1, &@1)) {
                object_free(&$1);
                YYABORT;
            }
            object_free(&$1);
            $<val_data>$ = $<val_data>0;
        }
      CreateValueDataListTailStmt
    | SAID ExpressionChainStmt
        {
            if (object_ValueDataListAdd(&$<val_data>0, &$2, &@2)) {
                object_free(&$2);
                YYABORT;
            }
            object_free(&$2);
            $<val_data>$ = $<val_data>0;
        }
      CreateValueDataListTailStmt

    | TAKE NUMBER_LIT TO_CALL VariableStmt
        {
            if (func_takeAndCall(&$2, &$4, &$<val_data>0, &@1)) {
                object_ValueDataListFree(&$<val_data>0);
                YYABORT;
            }

            $<val_data>$ = $<val_data>0;
        }
      FunctionCallResultStmt

    | PRINT
        {
            if (code_stdoutPrint(&$<val_data>0, true)) {
                object_ValueDataListFree(&$<val_data>0);
                YYABORT;
            }
            object_ValueDataListFree(&$<val_data>0);
        }
    | NAME_IT IDENT
        {
            if (object_ValueDataListAddDefaults(&$<val_data>0, &@1)) {
                free($2);
                object_ValueDataListFree(&$<val_data>0);
                YYABORT;
            }
            if (code_createVariable(&$<val_data>0, $2)) {
                object_ValueDataListFree(&$<val_data>0);
                YYABORT;
            }
            $<val_data>$ = $<val_data>0;
        }
      VariableDefineNextStmt
        {
            object_ValueDataListFree(&$<val_data>3);
        }
;

CreateValueDataListStmt
    : HERE_IS_A VAR_TYPE
        {
            if (object_ValueDataListCreate($2, NULL, &$$))
                YYABORT;
        }
    | HERE_ARE NUMBER_LIT VAR_TYPE
        {
            if (object_ValueDataListCreate($3, &$2, &$$))
                YYABORT;
        }
;

VariableDefineStmt
    : NAME_IT IDENT
        {
            if (object_ValueDataListAddDefaults(&$<val_data>0, &@1)) {
                free($2);
                YYABORT;
            }
            if (code_createVariable(&$<val_data>0, $2))
                YYABORT;
            $<val_data>$ = $<val_data>0;
        }
      VariableDefineNextStmt
;

VariableDefineNextStmt
    :
    | VariableDefineNextStmt SAID IDENT
        {
            if (code_createVariable(&$<val_data>0, $3))
                YYABORT;
        }
;

/* Expressions */
/* TODO: 運算式（四則/邏輯，鏈式）
 * 函式：code_expression/Mod, code_expressionChain/Mod
 * 注意：鏈式第一項用 code_expression，後續用 code_expressionChain；需更新 ctx->last_result
 */

/*
First = ExpressionStmt (code_expression)
Then = ExpressionChainStmt (code_expressionChain)
*/
ExpressionChainStmt
    : ExpressionStmt
        {
            $$ = $1;
            if (ctx->last_result.type == OBJECT_TYPE_REGISTER)
                object_free(&ctx->last_result);
            ctx->last_result = (Object){ OBJECT_TYPE_REGISTER, .value.symbol = symbol_clone($1.value.symbol)};
        }
    | ExpressionChainStmt ExpressionNextStmt
        {
            object_free(&$1);
            $$ = $2;
            if (ctx->last_result.type == OBJECT_TYPE_REGISTER)
                object_free(&ctx->last_result);
            ctx->last_result = (Object){ OBJECT_TYPE_REGISTER, .value.symbol = symbol_clone($2.value.symbol)};
        }
;

/*
$1：運算子 : OP_ADD
$3：介詞方向 : 於 / 以 對應的 bool
$2、$4：兩個值
*/
ExpressionStmt
    : EXP_MATH_OP ValueStmt EXP_PREPOSITION ValueStmt
        {
            $$ = code_expression($1, $3, &$2, &$4, &@2, &@4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | EXP_LOGIC_OP ValueStmt EXP_PREPOSITION ValueStmt
        {
            $$ = code_expression($1, $3, &$2, &$4, &@2, &@4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | EXP_BINARY_LOGIC_OP ValueStmt EXP_PREPOSITION ValueStmt
        {
            $$ = code_expression($1, $3, &$2, &$4, &@2, &@4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | EXP_MATH_OP ValueStmt EXP_PREPOSITION ValueStmt EXP_MATH_MOD_OP
        {
            $$ = code_expressionMod($1, $5, $3, &$2, &$4, &@1, &@5);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | ValueStmt EXP_LOGIC_OP ValueStmt
        {
            YYLTYPE savedLoc = yylloc;

            if ($3.type == OBJECT_TYPE_SYMBOL) {

            } 
            else if ($3.type == OBJECT_TYPE_REGISTER) {
                yylloc.first_column += 2;
            }    
            else {
                int rawWidth = @3.last_column - @3.first_column;
                int width = rawWidth;

                if (width < 1)
                    width = 1;
                if (rawWidth >= 1)
                    width++;

                yylloc.first_column += width;
            }

            $$ = code_expression($2, true, &$1, &$3, &@1, &@3);

            yylloc = savedLoc;
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | THOSE ValueStmt ValueStmt EXP_BINARY_LOGIC_OP
        {
            $$ = code_expression($4, true, &$2, &$3, &@2, &@3);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
;

ExpressionNextStmt
    : EXP_MATH_OP ValueStmt EXP_PREPOSITION ValueStmt
        {
            $$ = code_expressionChain($1, $3, &$2, &$4, &@2, &@4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | EXP_LOGIC_OP ValueStmt EXP_PREPOSITION ValueStmt
        {
            $$ = code_expressionChain($1, $3, &$2, &$4, &@2, &@4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | EXP_BINARY_LOGIC_OP ValueStmt EXP_PREPOSITION ValueStmt
        {
            $$ = code_expressionChain($1, $3, &$2, &$4, &@2, &@4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | EXP_MATH_OP ValueStmt EXP_PREPOSITION ValueStmt EXP_MATH_MOD_OP
        {
            $$ = code_expressionChainMod($1, $5, $3, &$2, &$4, &@1, &@5);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | THOSE ValueStmt ValueStmt EXP_BINARY_LOGIC_OP
        {
            $$ = code_expression($4, true, &$2, &$3, &@2, &@3);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
;

ValueLiteralOrLastStmt
    : ValueLiteralStmt
        {
            $$ = $1;
        }
    | ITS
        {
            /* 前面沒有運算結果，不能用 其 */
            if (ctx->last_result.type != OBJECT_TYPE_REGISTER) {
                yyerrorf("未有前算之果，無由稱『其』\n");
                YYABORT;
            }
            $$ = (Object){
                OBJECT_TYPE_REGISTER,
                .value.symbol = symbol_clone(ctx->last_result.value.symbol)
            };
        }
;

/* Value */
/* TODO: 值、字面值、變數查找
 * 函式：object_createStr/Number/Bool, scope_findSymbol, object_getIndex, code_getLength
 * 注意：ITS 取 ctx->last_result；陣列索引與長度為 ValueStmt 的延伸形式
 */
ValueStmt
    : ValueLiteralOrLastStmt
        {
            $$ = $1;
        }
    | VariableStmt
        {
            $$ = $1;
        }
    | VariableStmt INDEX ValueStmt
        {
            YYLTYPE savedLoc = yylloc;
            yylloc = @2;

            $$ = object_getIndex(&$1, &$3, &@1, &@3);

            yylloc = savedLoc;

            object_free(&$1);
            object_free(&$3);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | VariableStmt LENGTH
        {
            YYLTYPE savedLoc = yylloc;
            yylloc = @2;

            $$ = code_getLength(&$1, &@1);

            yylloc = savedLoc;
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
;

ThoseValueStmt
    : THOSE VariableStmt
        {
            $$ = $2;
        }
    | THOSE VariableStmt INDEX ValueStmt
        {
            YYLTYPE savedLoc = yylloc;
            yylloc = @3;
            yylloc.first_column++;

            $$ = object_getIndex(&$2, &$4, &@2, &@4);

            yylloc = savedLoc;

            object_free(&$2);
            object_free(&$4);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | THOSE VariableStmt LENGTH
        {
            YYLTYPE savedLoc = yylloc;
            yylloc = @3;

            $$ = code_getLength(&$2, &@2);

            yylloc = savedLoc;
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
;

LitOrVarStmt
    : SAID ValueLiteralStmt
        {
            $$ = $2;
        }
    | SAID VariableStmt
        {
            $$ = $2;
        }
    | ValueLiteralStmt
        {
            $$ = $1;
        }
;

ValueLiteralStmt
    : NUMBER_LIT
        {
            $$ = object_createNumber(&$1);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
    | BOOL_LIT
        {
            $$ = object_createBool($1);
        }
    | STR_LIT
        {
            $$ = object_createStr($1);
        }
;

VariableStmt
    : IDENT
        {
            $$ = scope_findSymbol($1);
            free($1);
            if ($$.type == OBJECT_TYPE_UNDEFINED)
                YYABORT;
        }
;

%%

#include "compiler.h"
