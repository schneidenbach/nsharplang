namespace NSharpLang.ColumnarEmitFacts.Tests

import System.Runtime.CompilerServices

static class ExtensionMetadataSubject {
    static func Twice(this value: string): string => value + value
    static func Plain(value: string): string => value
}

func ExtensionMetadataThrice(this value: string): string => value + value + value

test "extension metadata marks methods their hosts and the declaring assembly" {
    host := typeof(ExtensionMetadataSubject)
    extensionType := typeof(ExtensionAttribute)
    assert host.IsAbstract && host.IsSealed
    assert host.IsDefined(extensionType, false)
    assert host.Assembly.IsDefined(extensionType, false)
    assert (must host.GetMethod("Twice")).IsDefined(extensionType, false)
    assert !(must host.GetMethod("Plain")).IsDefined(extensionType, false)

    topLevelHost := must host.Assembly.GetType("NSharpLang.ColumnarEmitFacts.Tests.Program")
    assert topLevelHost.IsDefined(extensionType, false)
    assert (must topLevelHost.GetMethod("ExtensionMetadataThrice")).IsDefined(extensionType, false)
}
