-- Javap bytecode inspection: resolve parametrized test method signatures from compiled classes.
--
-- • resolve_parametrized_method_signature — run javap to extract method descriptor for parametrized tests

local M = {}

-- javap results by class name (the former `cache-util.java.javap_results_map` of the Neovim config).
local javap_results_map = {}

---@return table|nil
local exec_javap_cached = function(class_name, class_path)
    local result = javap_results_map[class_name]
    if result then
        return result
    end

    -- Pass argv directly (no shell) so "$" in nested class names
    -- (e.g. Outer$Inner) is not expanded away by the shell.
    local obj = vim.system({ "javap", "-cp", class_path, class_name }, { text = true }):wait()
    result = obj.stdout or ""

    --[[ 
    Compiled from "Something1Test.java"
    public class ua.serhii.application.Something1Test {
        public ua.serhii.application.Something1Test();
        void testSomething();
        void testSomething1();
        void someMonths_scv(int, java.lang.String, java.lang.Integer, ua.serhii.application.model.TestArgs$Role);
        void someMonths_enum(ua.serhii.application.Something1Test$TestMonth);
        void testPersonFromCsv(ua.serhii.application.model.Person);
        void testPersonAge(ua.serhii.application.model.Person);
        static java.util.stream.Stream<ua.serhii.application.model.Person> personProvider();
    }
    ]]
    if not result or result == "" then
        return nil
    end
    -- filter with no args
    local filtered_result = vim.iter(vim.split(result, "\n", { trimempty = true }))
        :filter(function(l)
            return not l:match("%(%s*%)")
        end)
        :totable()

    -- local pattern = "%s*([%w%.$<>_]+)%s+([%w_]+)%s*%(([^)]*)%)"
    -- local filtered_result = vim.iter(result:gmatch(pattern))
    --     :map(function(return_type, name, params)
    --         return { return_type = return_type, name = name, params = params }
    --     end)
    --     :filter(function(entry)
    --         return entry.name == method_id
    --     end)
    --     :totable()

    javap_results_map[class_name] = filtered_result
    return filtered_result
end

--- Split a parameter list at its top-level commas (a comma inside generics, as in `Map<K, V>`, stays).
---@param params string e.g. "int, java.util.Map<java.lang.String, java.lang.Integer>"
---@return string[]
local function split_params(params)
    local out, depth, start = {}, 0, 1
    for i = 1, #params do
        local ch = params:sub(i, i)
        if ch == "<" then
            depth = depth + 1
        elseif ch == ">" then
            depth = depth - 1
        elseif ch == "," and depth == 0 then
            out[#out + 1] = vim.trim(params:sub(start, i - 1))
            start = i + 1
        end
    end
    local last = vim.trim(params:sub(start))
    if last ~= "" then
        out[#out + 1] = last
    end
    return out
end

--- A type as the JUnit method selector needs it: generics removed, varargs as an array.
--- `java.util.List<java.lang.String>` -> `java.util.List`, `java.lang.String...` -> `java.lang.String[]`.
---@param t string
---@return string
local function erased_type(t)
    return (vim.trim(t):gsub("%b<>", ""):gsub("%.%.%.$", "[]"))
end

--- The simple name of a type, to compare a source type with a javap type: no generics, no package, no outer class.
--- `java.util.List<java.lang.String>` and `List<String>` -> `List`; `Outer$Inner` and `Outer.Inner` -> `Inner`.
---@param t string
---@return string
local function simple_type(t)
    local erased = erased_type(t):gsub("%s+", "")
    local base, dims = erased:match("^(.-)(%[.*)$")
    base = base or erased
    return (base:match("([%w_]+)$") or base) .. (dims or "")
end

--- The parameter list of the javap method line of `method_name` (exact name) whose parameter types match the source
--- types (same count, same simple names, so the right overload), as the selector needs it: "(int, java.util.List)".
---@param class_details string[] javap lines of the class (the methods with parameters)
---@param method_name string
---@param source_types string[] the parameter types as written in the source
---@return string|nil
local function match_overload(class_details, method_name, source_types)
    for _, line in ipairs(class_details) do
        local name, params = line:match("([%w_$]+)%((.*)%)")
        if name == method_name then
            local javap_types = split_params(params)
            local same = #javap_types == #source_types
            for i = 1, same and #javap_types or 0 do
                if simple_type(javap_types[i]) ~= simple_type(source_types[i]) then
                    same = false
                    break
                end
            end
            if same then
                return "(" .. table.concat(vim.tbl_map(erased_type, javap_types), ", ") .. ")"
            end
        end
    end
    return nil
end

--- The selector parameter list of a test method from the compiled class. No match in the cached javap output (a new,
--- renamed or changed method after a compile) runs javap once more.
---@param source_params string the parameter types as written in the source, e.g. "int, List<String>"
---@return string|nil
local resolve_test_method_params = function(class_name, method_name, source_params, classpath)
    local source_types = split_params(source_params)
    local atempts = 0
    while atempts < 2 do
        local class_details = exec_javap_cached(class_name, classpath)
        if not class_details then
            return nil
        end

        local params = match_overload(class_details, method_name, source_types)
        if params then
            return params
        end

        -- possible only after caching and new or rename method, clean and rerun
        javap_results_map[class_name] = nil
        atempts = atempts + 1
        -- vim.notify(atempts)
    end
    return nil
end

---@return string
function M.resolve_parametrized_method_signature(method_qualified_name, class_path)
    local class_name, method_name, method_parameters = method_qualified_name:match("^([^%#]+)#([^%(]+)(%([^)]*%))$")
    if not method_parameters or method_parameters == "()" then
        return method_qualified_name
    end

    local resolved_method_parameters =
        resolve_test_method_params(class_name, method_name, method_parameters:sub(2, -2), class_path)
    if resolved_method_parameters then
        local final_qualifier = class_name .. "#" .. method_name .. resolved_method_parameters
        -- print(final_qualifier)
        return final_qualifier
    end
    vim.notify("Default qualitied name will be used " .. method_qualified_name, vim.log.levels.WARN)
    return method_qualified_name
end

return M
