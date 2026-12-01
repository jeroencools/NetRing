# NetRing menu categories.
# The order of this list is the order (and the number) in the main menu, so
# numbers stay the same when modules are added. A module refers to a category
# with its Key in module.psd1, for example: Category = 'connectivity'.
# Modules with an unknown category end up in an extra category 'Other'.
@{
    # Ordered from your own computer outwards. Add new categories at the
    # bottom only, so the numbers of the existing ones never change.
    Categories = @(
        @{ Key = 'local';        Name = 'This machine' }   # how is my computer set up?
        @{ Key = 'discovery';    Name = 'Discovery' }      # what is on the network?
        @{ Key = 'connectivity'; Name = 'Connectivity' }   # can I reach it, along which path?
        @{ Key = 'web';          Name = 'DNS & Web' }      # does the name resolve, what does the server answer?
        @{ Key = 'security';     Name = 'Security' }       # is it set up safely?
        @{ Key = 'monitoring';   Name = 'Monitoring' }     # what happens over time?
        @{ Key = 'calculators';  Name = 'Calculators' }    # work it out without a network
    )
}
