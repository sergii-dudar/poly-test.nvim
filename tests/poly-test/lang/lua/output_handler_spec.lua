local helper = require("reef.spec_helper")

-- The busted output handler runs inside busted: a fake `busted` module stands in for the real one while the handler
-- is built (the real modules go back after each test, the running busted keeps its own references).
describe("poly-test.lang.lua.output_handler", function()
    local saved
    local subscriptions
    local parents
    local output_file

    --- The entries the handler wrote (one JSON line each).
    local function entries()
        local lines = {}
        for line in io.lines(output_file) do
            table.insert(lines, line)
        end
        return lines
    end

    --- Publish an event to the handler, as busted does.
    local function publish(channel, ...)
        for _, s in ipairs(subscriptions) do
            if s.channel == channel then
                s.fn(...)
            end
        end
    end

    local file = { descriptor = "file", name = "/repo/spec/calc_spec.lua" }
    local outer = { descriptor = "describe", name = "outer" }
    local inner = { descriptor = "describe", name = "inner" }
    local hook = { descriptor = "before_each", name = "before_each" }

    before_each(function()
        helper.reset_vim()
        saved = {}
        for _, name in ipairs({ "busted", "busted.outputHandlers.base", "busted.outputHandlers.utfTerminal" }) do
            saved[name] = package.loaded[name]
        end
        subscriptions = {}
        parents = { [outer] = file, [inner] = outer, [hook] = inner }
        package.loaded["busted"] = {
            parent = function(element)
                return parents[element]
            end,
            subscribe = function(channel, fn)
                table.insert(subscriptions, { channel = table.concat(channel, ","), fn = fn })
            end,
        }
        package.loaded["busted.outputHandlers.base"] = function()
            return {}
        end
        package.loaded["busted.outputHandlers.utfTerminal"] = function()
            return { subscribe = function() end }
        end
        output_file = os.tmpname()
        helper.reload("poly-test.lang.lua.output_handler")({ arguments = { output_file } })
    end)

    after_each(function()
        for name, module in pairs(saved) do
            package.loaded[name] = module
        end
        os.remove(output_file)
        helper.clear_stub_modules({ "poly-test.lang.lua.output_handler" })
    end)

    it("records an error of a hook as a failed entry named after the describe chain and the hook", function()
        -- when
        publish("error", hook, inner, "boom in before_each", { traceback = "tb" })

        -- then
        local lines = entries()
        assert.are.equal(1, #lines)
        assert.matches('"file":"/repo/spec/calc_spec.lua"', lines[1], 1, true)
        assert.matches('"descriptions":["outer","inner","<before_each error>"]', lines[1], 1, true)
        assert.matches('"status":"error"', lines[1], 1, true)
        assert.matches('"message":"boom in before_each"', lines[1], 1, true)
    end)

    it("records an error of a describe body below its describe chain", function()
        -- when
        publish("error", inner, outer, "boom in describe", nil)

        -- then
        local lines = entries()
        assert.are.equal(1, #lines)
        assert.matches('"descriptions":["outer","inner","<describe error>"]', lines[1], 1, true)
    end)

    it("leaves an it error to its own handler and ignores an error without a block", function()
        -- given
        local test = { descriptor = "it", name = "adds" }
        parents[test] = inner

        -- when
        publish("error", test, inner, "boom in it", nil)
        publish("error", { descriptor = "suite", name = "suite" }, nil, "boom in suite", nil)

        -- then
        assert.are.same({}, entries())
    end)
end)
