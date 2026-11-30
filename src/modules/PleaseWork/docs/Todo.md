# TODO

- [ ] Tasks beginning with an underscore should be considered hidden/internal.
- [ ] Ensure that the base PleaseWork cmdlet does not take positional parameters other than the task name so users can effectively forward remaining arguments to the task itself. This would be in service of calling CLI utilities from those tasks that depend on positional params themselves.
- [ ] The switch to runspaces means that attempting to run commands that rely on user interaction will fail. Possible solutions involve passing the parent host to InitialSessionState as `$ParentHost` and calling methods off it or assigning the runspace to a new Powershell instance.
