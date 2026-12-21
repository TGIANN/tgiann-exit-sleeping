---@param ... any
function DebugLog(...)
    if not config.debug then return end
    print("[tgiann-exit-sleeping]", ...)
end
