-- Return whether a held window object no longer has a window behind it.
-- Check the role too: a closed window keeps returning its app while the app runs, but its accessibility role reads blank.
function isWindowClosed(window)
    if window:application() == nil then
        return true
    elseif window:role() == '' then
        return true
    end
    return false
end

return isWindowClosed
