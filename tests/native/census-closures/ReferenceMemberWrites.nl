namespace NSharpLang.CensusClosures.Tests

import System
import System.Threading.Tasks

// Writing a MEMBER of a captured reference changes the object, not the variable: the lambda and the
// enclosing body still share one object, so the capture is the variable's value either way.
class Outcome {
    Text: string

    constructor() {
        Text = ""
    }
}

class Budget {
    Millis: int

    constructor(ms: int) {
        Millis = ms
    }
}

class Worker {
    budget: Budget

    constructor() {
        budget = new Budget(500)
    }

    static func Fill(limit: Budget, outcome: Outcome) {
        outcome.Text = "done " + limit.Millis.ToString()
    }

    func Run(outcome: Outcome) {
        limit := budget
        job := Task.Run(() => Worker.Fill(limit, outcome))
        finished := job.Wait(limit.Millis + 2000)
        if !finished {
            outcome.Text = "abandoned"
        }
    }
}

func ReadAfterMemberWrite(outcome: Outcome): string {
    read: Func<string> = () => outcome.Text
    outcome.Text = "written"
    return read()
}

record CapturedStatus {
    Text: string
}

class StatusDesk {
    static func Keep(status: CapturedStatus): CapturedStatus => status
}

func CopyCapturedRecord(): string {
    status := new CapturedStatus { Text: "original" }
    Text := "copy"
    worker := Task.Run(() => StatusDesk.Keep(status with { Text: Text }))
    return status.Text + "|" + worker.Result.Text
}
