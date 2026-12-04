using namespace System.Collections.Generic
using namespace System.Management.Automation.Language

<#
.SYNOPSIS
    Parses ordered task declarations from a scriptblock without invoking it.
#>
function Get-TaskDeclaration {
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [scriptblock] $ScriptBlock
    )

    $SourceText = $ScriptBlock.Ast.Extent.Text
    $Tokens = $null
    $ParseErrors = $null
    $ParsedAst = [Parser]::ParseInput(
        $SourceText,
        [ref] $Tokens,
        [ref] $ParseErrors
    )

    $CommentTokens = @($Tokens | Where-Object {
        $_.Kind -eq [TokenKind]::Comment
    })

    $TaskNames = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($Statement in $ParsedAst.EndBlock.Statements) {
        # Only top-level, single-command pipelines can be task declarations.
        if (-not ($Statement -is [PipelineAst]) -or
            $Statement.PipelineElements.Count -ne 1 -or
            -not ($Statement.PipelineElements[0] -is [CommandAst])
        ) {
            continue
        }

        $CommandAst = $Statement.PipelineElements[0]
        $CommandToken = $CommandAst.GetCommandName()

        # The trailing colon distinguishes task declarations from ordinary commands.
        if ([string]::IsNullOrEmpty($CommandToken) -or
            -not $CommandToken.EndsWith(':')
        ) {
            continue
        }

        $TaskName = $CommandToken.TrimEnd(':')
        if ([string]::IsNullOrEmpty($TaskName)) {
            throw 'Task names cannot be empty.'
        }

        if (-not $TaskNames.Add($TaskName)) {
            throw "Task '$TaskName' is declared more than once."
        }

        $CommandElements = $CommandAst.CommandElements
        if ($CommandElements.Count -lt 2 -or
            -not ($CommandElements[-1] -is [ScriptBlockExpressionAst])
        ) {
            throw "Task '$TaskName' must end with a scriptblock body."
        }

        $Dependencies = [List[string]]::new()
        $PathSpecs = [List[string]]::new()
        $ElementIndex = 1
        while ($ElementIndex -lt ($CommandElements.Count - 1)) {
            $DependencyAst = $CommandElements[$ElementIndex]
            if (
                -not ($DependencyAst -is [StringConstantExpressionAst]) -or
                $DependencyAst.StringConstantType -ne [StringConstantType]::BareWord
            ) {
                throw "Dependencies for task '$TaskName' must be bare task names."
            }

            if ($DependencyAst.Value -ine 'changed') {
                $Dependencies.Add($DependencyAst.Value)
                $ElementIndex++
                continue
            }

            $ElementIndex++
            if ($ElementIndex -ge ($CommandElements.Count - 1) -or
                -not ($CommandElements[$ElementIndex] -is [ParenExpressionAst])
            ) {
                throw "Changeset filter for task '$TaskName' must use changed('pathspec', ...)."
            }

            $FilterPipeline = $CommandElements[$ElementIndex].Pipeline
            if ($FilterPipeline.PipelineElements.Count -ne 1 -or
                -not ($FilterPipeline.PipelineElements[0] -is [CommandExpressionAst])
            ) {
                throw "Changeset filters for task '$TaskName' must contain only string pathspecs."
            }

            $FilterExpression = $FilterPipeline.PipelineElements[0].Expression
            if ($FilterExpression -is [ArrayLiteralAst]) {
                $FilterElements = @($FilterExpression.Elements)
            } else {
                $FilterElements = @($FilterExpression)
            }

            if ($FilterElements.Count -eq 0) {
                throw "Changeset filter for task '$TaskName' must contain at least one pathspec."
            }

            foreach ($FilterElement in $FilterElements) {
                if (-not ($FilterElement -is [StringConstantExpressionAst]) -or
                    [string]::IsNullOrWhiteSpace($FilterElement.Value)
                ) {
                    throw "Changeset filters for task '$TaskName' must contain only string pathspecs."
                }
                $PathSpecs.Add($FilterElement.Value)
            }
            $ElementIndex++
        }

        $Comments = [List[string]]::new()
        $CommentBoundary = $CommandAst.Extent.StartOffset
        $CommentBoundaryLine = $CommandAst.Extent.StartLineNumber

        foreach ($CommentToken in (
            $CommentTokens |
            Where-Object { $_.Extent.EndOffset -le $CommentBoundary } |
            Sort-Object { $_.Extent.StartOffset } -Descending
        )) {
            if ($CommentToken.Extent.EndLineNumber -ne ($CommentBoundaryLine - 1)) {
                break
            }

            $Gap = $SourceText.Substring(
                $CommentToken.Extent.EndOffset,
                $CommentBoundary - $CommentToken.Extent.EndOffset
            )

            if (-not [string]::IsNullOrWhiteSpace($Gap)) {
                break
            }

            $Comments.Insert(0, $CommentToken.Text)
            $CommentBoundary = $CommentToken.Extent.StartOffset
            $CommentBoundaryLine = $CommentToken.Extent.StartLineNumber
        }

        # Preserve parameter metadata for dynamic binding without loading or executing the TaskFile.
        $TaskBodyAst = $CommandElements[-1].ScriptBlock
        $ParameterAsts = if ($null -ne $TaskBodyAst.ParamBlock) {
            $TaskBodyAst.ParamBlock.Parameters
        }
        $ResolvedTaskOptions = Resolve-TaskOptions `
            -Name $TaskName `
            -ScriptBlockAst $TaskBodyAst

        Write-Output ([pscustomobject] @{
            Name = $TaskName
            CommandToken = $CommandToken
            Dependencies = $Dependencies.ToArray()
            PathSpecs = $PathSpecs.ToArray()
            ParameterAsts = $ParameterAsts
            Options = $ResolvedTaskOptions.Options
            ScriptBlockText = $ResolvedTaskOptions.ScriptBlockText
            Comments = $Comments.ToArray()
            Description = Get-TaskDescription -Comments $Comments.ToArray()
            Help = Get-PleaseWorkTaskHelp -ScriptBlockAst $TaskBodyAst
        })
    }
}
